import 'dart:convert';

import '../../Extensions/RepoGuard.dart';
import '../../Extensions/SourceMethods.dart';
import '../../Models/Source.dart';
import '../Shared/ScriptRepoBackend.dart';
import 'Models/Source.dart';
import 'Models/StremioManifest.dart';
import 'StremioHttpClient.dart';
import 'StremioSourceMethods.dart';

/// Stremio add-ons (ported from RyanYuuki/AnymeXExtensionRuntimeBridge).
/// Each repository link is one add-on manifest; nothing is preinstalled.
class StremioExtensions extends ScriptRepoExtensions<StremioSource> {
  @override
  String get id => 'stremio';

  @override
  String get name => 'Stremio';

  @override
  String get icon =>
      'packages/dartotsu_extension_bridge/assets/images/stremio.svg';

  @override
  bool get supportsManga => false;

  @override
  Set<RepoFormat> get repoFormats => const {RepoFormat.stremio};

  @override
  List<Source> Function((String body, String repoUrl, ItemType type))
  get parseRepoIsolate => _parse;

  static List<Source> _parse((String, String, ItemType) args) {
    final (body, url, type) = args;
    if (type != ItemType.anime) return const [];
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> ||
        decoded['id'] == null ||
        decoded['resources'] == null) {
      return const [];
    }
    final manifest = StremioManifest.fromJson(decoded, transportUrl: url);
    return [
      StremioSource(
        id: '${manifest.id}@$url',
        name: manifest.name,
        baseUrl: url,
        lang: 'all',
        iconUrl: manifest.logo ?? '',
        version: manifest.version,
        itemType: type,
        repo: url,
        manifest: body,
      ),
    ];
  }

  @override
  Stream<double> addRepo(String repoUrl, ItemType type) =>
      super.addRepo(StremioHttpClient.normalizeManifestUrl(repoUrl), type);

  @override
  Future<StremioSource> download(StremioSource source) async {
    source.manifest = await fetchText(source.baseUrl!);
    return source;
  }

  @override
  StremioSource Function(Map<String, dynamic>) get sourceFromJson =>
      StremioSource.fromJson;

  static StremioManifest manifestOf(StremioSource source) =>
      StremioManifest.fromJson(
        jsonDecode(source.manifest!) as Map<String, dynamic>,
        transportUrl: source.baseUrl ?? '',
      );

  @override
  (Type, SourceMethods Function(Source)) get sourceMethodFactories => (
    StremioSource,
    (source) => StremioSourceMethods(
      source,
      manifestOf(source as StremioSource),
      // Every installed add-on can contribute subtitles.
      allInstalledManifests: () => [
        for (final s in loadInstalled(ItemType.anime))
          if (s.manifest != null) manifestOf(s),
      ],
    ),
  );

  @override
  Set<String> get schemes => {'stremio'};

  @override
  void handleSchemes(Uri uri) {
    // stremio://host/path/manifest.json
    // or <scheme>://add-repo?url=...
    final url = uri.host == 'add-repo'
        ? uri.queryParameters['url'] ?? ''
        : StremioHttpClient.normalizeManifestUrl(uri.toString());
    super.handleSchemes(Uri(queryParameters: {'url': url}));
  }
}
