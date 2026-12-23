import 'dart:async';
import 'dart:convert';

import '../../Extensions/SourceMethods.dart';
import '../../Logger.dart';
import '../../Models/DEpisode.dart';
import '../../Models/DMedia.dart';
import '../../Models/Page.dart';
import '../../Models/Pages.dart';
import '../../Models/Source.dart';
import '../../Models/SourcePreference.dart';
import '../../Models/Video.dart';
import 'Models/StremioManifest.dart';
import 'Models/StremioMeta.dart';
import 'Models/StremioStream.dart';
import 'StremioHttpClient.dart';
import 'StremioSubtitleResolver.dart';

/// What a catalog entry or an episode points at. Stremio addresses everything
/// by type and id, and one catalog can mix types, so both are kept in the url.
class StremioRef {
  final String type;
  final String id;

  const StremioRef(this.type, this.id);

  static const _prefix = 'stremio:';

  factory StremioRef.parse(String url, {required String fallbackType}) {
    if (url.startsWith(_prefix)) {
      final rest = url.substring(_prefix.length);
      final at = rest.indexOf(':');
      if (at > 0) {
        return StremioRef(rest.substring(0, at), rest.substring(at + 1));
      }
    }
    // Entries saved before the type was part of the url.
    return StremioRef(fallbackType, url);
  }

  @override
  String toString() => '$_prefix$type:$id';
}

class StremioSourceMethods extends SourceMethods {
  final Source _source;
  final StremioManifest manifest;
  final List<StremioManifest> Function()? allInstalledManifests;

  static const String cinemetaBaseUrl =
      'https://v3-cinemeta.strem.io/manifest.json';

  /// Add-ons choose their own page size, so `skip` is the number of entries
  /// received so far: catalog -> page -> skip.
  static final _skips = <String, Map<int, int>>{};

  StremioSourceMethods(
    this._source,
    this.manifest, {
    this.allInstalledManifests,
  });

  @override
  Source get source => _source;

  static const _typeOrder = ['anime', 'series', 'movie', 'tv'];

  String get _defaultType =>
      _typeOrder.where(manifest.types.contains).firstOrNull ??
      manifest.types.firstOrNull ??
      'series';

  List<StremioManifest> get _installed =>
      allInstalledManifests?.call() ?? [manifest];

  /// Catalogs that can be listed without the user typing anything.
  List<StremioManifestCatalog> get _feeds {
    final feeds = [
      for (final c in manifest.catalogs)
        if (c.extra.every(
          (e) => !e.isRequired || (e.name == 'genre' && e.options.isNotEmpty),
        ))
          c,
    ];
    int rank(StremioManifestCatalog c) {
      final i = _typeOrder.indexOf(c.type);
      return i == -1 ? _typeOrder.length : i;
    }

    // Stable: keeps the add-on's own order within a type.
    final ordered = <StremioManifestCatalog>[];
    for (var r = 0; r <= _typeOrder.length; r++) {
      ordered.addAll(feeds.where((c) => rank(c) == r));
    }
    return ordered;
  }

  String? _requiredGenre(StremioManifestCatalog c) => c.extra
      .where((e) => e.name == 'genre' && e.isRequired)
      .firstOrNull
      ?.options
      .firstOrNull;

  Future<List<StremioMetaPreview>> _fetchCatalog(String url) async {
    final decoded = jsonDecode(await StremioHttpClient.get(url));
    if (decoded is! Map) return const [];
    final raw = decoded['metas'] ?? decoded['metasDetailed'];
    return [
      for (final m in (raw is List ? raw : const []).whereType<Map>())
        StremioMetaPreview.fromJson(Map<String, dynamic>.from(m)),
    ];
  }

  static Pages _pages(Iterable<StremioMetaPreview> metas, {required bool more}) {
    final seen = <String>{};
    return Pages(
      list: [
        for (final meta in metas)
          if (meta.id.isNotEmpty && seen.add(meta.id))
            meta.toDMedia()..url = StremioRef(meta.type, meta.id).toString(),
      ],
      hasNextPage: more,
    );
  }

  /// One page of a catalog of this add-on.
  Future<Pages> _page(
    StremioManifestCatalog catalog,
    int page, {
    String? search,
    String? genre,
  }) async {
    if (page > 1 && !catalog.supportsSkip) {
      return Pages(list: [], hasNextPage: false);
    }
    final wantedGenre = genre ?? _requiredGenre(catalog);
    String url(int skip) => StremioHttpClient.buildCatalogUrl(
      manifest.transportUrl,
      catalog.type,
      catalog.id,
      search: search,
      genre: wantedGenre,
      skip: skip > 0 ? skip : null,
    );

    final skips = _skips.putIfAbsent(url(0), () => {});
    final skip = page <= 1 ? 0 : skips[page] ?? (page - 1) * 100;
    final metas = await _fetchCatalog(url(skip));
    skips[page + 1] = skip + metas.length;
    return _pages(metas, more: catalog.supportsSkip && metas.isNotEmpty);
  }

  /// Anime from Cinemeta, for add-ons that only provide streams.
  Future<Pages> _cinemetaFeed(String catalog, int page, {String? genre}) async {
    Future<List<StremioMetaPreview>> fetch(String type) => _fetchCatalog(
      StremioHttpClient.buildCatalogUrl(
        cinemetaBaseUrl,
        type,
        catalog,
        genre: genre ?? 'Animation',
        skip: page > 1 ? (page - 1) * 50 : null,
      ),
    );
    final results = await Future.wait([fetch('series'), fetch('movie')]);
    final series = results[0], movies = results[1];
    return _pages(
      [
        for (var i = 0; i < series.length || i < movies.length; i++) ...[
          if (i < series.length) series[i],
          if (i < movies.length) movies[i],
        ],
      ],
      more: series.length >= 40,
    );
  }

  @override
  Future<Pages> getPopular(int page) {
    final feeds = _feeds;
    final popular = RegExp('popular', caseSensitive: false);
    final feed =
        feeds.where((c) => popular.hasMatch('${c.id} ${c.name}')).firstOrNull ??
        feeds.firstOrNull;
    return feed != null ? _page(feed, page) : _cinemetaFeed('top', page);
  }

  @override
  Future<Pages> getLatestUpdates(int page) {
    final feeds = _feeds;
    if (feeds.isEmpty) {
      // Cinemeta's "new" catalog is filtered by year, not by genre.
      return _cinemetaFeed('year', page, genre: '${DateTime.now().year}');
    }
    final latest = RegExp(
      r'airing|latest|new|recent|season|year',
      caseSensitive: false,
    );
    final feed =
        feeds.where((c) => latest.hasMatch('${c.id} ${c.name}')).firstOrNull ??
        feeds.elementAtOrNull(1) ??
        feeds.first;
    return _page(feed, page);
  }

  @override
  Future<Pages> search(String query, int page, List<dynamic> filters) async {
    if (query.trim().isEmpty) return getPopular(page);

    String? genre;
    for (final f in filters) {
      if (f is Map && f.containsKey('genre')) genre = f['genre']?.toString();
    }

    // Anime add-ons split shows and films across catalogs: ask all of them.
    final catalogs = manifest.catalogs
        .where(
          (c) =>
              c.supportsSearch &&
              c.extra.every(
                (e) =>
                    !e.isRequired ||
                    e.name == 'search' ||
                    (e.name == 'genre' && e.options.isNotEmpty),
              ),
        )
        .take(6)
        .toList();

    final List<Future<Pages>> requests;
    if (catalogs.isNotEmpty) {
      requests = [
        for (final c in catalogs)
          if (page == 1 || c.supportsSkip)
            _page(c, page, search: query, genre: genre),
      ];
    } else if (page == 1) {
      requests = [
        for (final type in const ['series', 'movie'])
          _fetchCatalog(
            StremioHttpClient.buildCatalogUrl(
              cinemetaBaseUrl,
              type,
              'top',
              search: query,
            ),
          ).then((metas) => _pages(metas, more: false)),
      ];
    } else {
      requests = [];
    }

    Object? failure;
    final results = await Future.wait([
      for (final request in requests)
        request.then<Pages?>(
          (p) => p,
          onError: (Object e) {
            failure = e;
            Logger.log('${manifest.name}: search failed: $e');
            return null;
          },
        ),
    ]);
    final found = results.nonNulls.toList();
    if (found.isEmpty && failure != null) throw failure!;

    final seen = <String>{};
    return Pages(
      list: [
        for (final pages in found)
          for (final media in pages.list)
            if (seen.add(media.url ?? '')) media,
      ],
      hasNextPage: found.any((p) => p.hasNextPage),
    );
  }

  @override
  Future<DMedia> getDetail(DMedia media) async {
    final url = media.url ?? '';
    if (url.isEmpty) return media;
    final ref = StremioRef.parse(url, fallbackType: _defaultType);

    // This add-on first, then any other that describes the id, then Cinemeta.
    final requests = <String>{
      for (final addon in [manifest, ..._installed])
        if (addon.supportsResource('meta', ref.type, ref.id))
          StremioHttpClient.buildMetaUrl(addon.transportUrl, ref.type, ref.id),
      if (ref.id.startsWith('tt'))
        for (final type in {
          if (ref.type == 'movie') 'movie' else 'series',
          'series',
          'movie',
        })
          StremioHttpClient.buildMetaUrl(cinemetaBaseUrl, type, ref.id),
    };

    Object? failure;
    for (final request in requests) {
      try {
        final decoded = jsonDecode(await StremioHttpClient.get(request));
        if (decoded is! Map<String, dynamic>) continue;
        final detail = StremioMetaDetail.fromJson(decoded);
        if (detail.name.isEmpty) continue;
        return _toMedia(detail, media, ref);
      } catch (e) {
        failure = e;
        Logger.log('${manifest.name}: meta failed for ${ref.id}: $e');
      }
    }
    if (failure != null) throw failure;
    return media;
  }

  DMedia _toMedia(StremioMetaDetail detail, DMedia media, StremioRef ref) {
    // Specials (season 0) go after the regular seasons.
    int season(StremioMetaVideo v) =>
        v.season == null ? 1 : (v.season == 0 ? 1 << 20 : v.season!);
    final videos = [...detail.videos]
      ..sort((a, b) {
        final bySeason = season(a).compareTo(season(b));
        return bySeason != 0
            ? bySeason
            : (a.episode ?? 0).compareTo(b.episode ?? 0);
      });

    final result = detail.toDMedia()..url = media.url;
    result.episodes = videos.isEmpty
        ? [
            for (final episode in result.episodes ?? <DEpisode>[])
              episode..url = StremioRef(ref.type, ref.id).toString(),
          ]
        : [
            for (var i = 0; i < videos.length; i++)
              videos[i].toDEpisode()
                ..url = StremioRef(ref.type, videos[i].id).toString()
                // Kitsu and friends number episodes without a season.
                ..episodeNumber = '${videos[i].episode ?? i + 1}',
          ];
    return result;
  }

  @override
  Future<List<PageUrl>> getPageList(DEpisode episode) async => [];

  @override
  Future<List<Video>> getVideoList(DEpisode episode) async {
    final url = episode.url ?? '';
    if (url.isEmpty) return [];
    final ref = StremioRef.parse(url, fallbackType: _defaultType);

    // The type each add-on wants to be asked with, if it streams this id.
    String? streamType(StremioManifest addon) => {
      ref.type,
      if (ref.type == 'anime' || ref.type == 'tv') 'series',
    }.where((t) => addon.supportsResource('stream', t, ref.id)).firstOrNull;

    // A catalog-only add-on borrows the streams of the installed stream ones,
    // as Stremio itself does.
    final addons = streamType(manifest) != null
        ? [manifest]
        : _installed.where((a) => streamType(a) != null).toList();

    Object? failure;
    final results = await Future.wait([
      for (final addon in addons)
        _streams(addon, streamType(addon)!, ref.id).onError((e, _) {
          failure = e;
          Logger.log('${addon.name}: streams failed for ${ref.id}: $e');
          return const [];
        }),
    ]);
    final items = results.expand((r) => r).toList();
    final videos = items.map((i) => i.toVideo()).nonNulls.toList();
    if (videos.isEmpty) {
      if (failure != null) throw failure!;
      return [];
    }

    final subtitles = await StremioSubtitleResolver.resolveSubtitles(
      installedAddons: _installed,
      type: ref.type == 'anime' ? 'series' : ref.type,
      videoId: ref.id,
      behaviorHints: items.first.behaviorHints,
      streamUrl: items.first.url,
      timeout: const Duration(seconds: 6),
    );
    if (subtitles.isNotEmpty) {
      for (final video in videos) {
        video.subtitles = [...?video.subtitles, ...subtitles];
      }
    }
    return videos;
  }

  Future<List<StreamItem>> _streams(
    StremioManifest addon,
    String type,
    String id,
  ) async {
    final response = await StremioHttpClient.get(
      StremioHttpClient.buildStreamUrl(addon.transportUrl, type, id),
      // Add-ons that search on demand are slow.
      timeout: const Duration(seconds: 30),
    );
    final decoded = jsonDecode(response);
    final raw = decoded is Map ? decoded['streams'] : null;
    return [
      for (final m in (raw is List ? raw : const []).whereType<Map>())
        StreamItem.fromJson(
          Map<String, dynamic>.from(m),
          addonName: addon.name,
          addonId: addon.id,
        ),
    ];
  }

  @override
  Future<String?> getNovelContent(DEpisode episode) async => null;

  // A Stremio add-on is configured on its own web page, which puts the choices
  // into the manifest link; there is nothing to change inside the app.
  @override
  Future<List<SourcePreference>> getPreference() async => [];

  @override
  Future<bool> setPreference(SourcePreference pref, dynamic value) async =>
      false;
}
