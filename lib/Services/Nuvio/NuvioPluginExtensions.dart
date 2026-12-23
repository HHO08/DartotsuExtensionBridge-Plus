import 'dart:convert';

import '../../Extensions/RepoGuard.dart';
import '../../Extensions/SourceMethods.dart';
import '../../Models/Source.dart';
import '../Shared/ScriptRepoBackend.dart';
import 'Models/PluginManifest.dart';
import 'Models/Source.dart';
import 'NuvioPluginSourceMethods.dart';
import 'NuvioScraperStore.dart';

/// Nuvio scraper plugins (ported from RyanYuuki/AnymeXExtensionRuntimeBridge).
class NuvioPluginExtensions extends ScriptRepoExtensions<NuvioSource> {
  @override
  String get id => 'nuvio';

  @override
  String get name => 'Nuvio';

  @override
  String get icon =>
      'packages/dartotsu_extension_bridge/assets/images/nuvio.png';

  @override
  bool get supportsManga => false;

  @override
  Set<RepoFormat> get repoFormats => const {RepoFormat.nuvio};

  @override
  List<Source> Function((String body, String repoUrl, ItemType type))
  get parseRepoIsolate => _parse;

  static String normalizeManifestUrl(String rawUrl) {
    final uri = Uri.tryParse(
      rawUrl.contains('://') ? rawUrl.trim() : 'https://${rawUrl.trim()}',
    );
    if (uri == null) return rawUrl;
    var path = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (!path.endsWith('.json')) path = '$path/manifest.json';
    return uri.replace(path: path).removeFragment().toString();
  }

  static List<Source> _parse((String, String, ItemType) args) {
    final (body, url, type) = args;
    if (type != ItemType.anime) return const [];
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> || decoded['scrapers'] is! List) {
      return const [];
    }
    final manifest = PluginManifest.fromJson(decoded, repositoryUrl: url);
    return [
      for (final s in manifest.scrapers)
        if (s.enabled && s.filename.isNotEmpty)
          NuvioSource(
            id: '${s.id}@$url',
            name: s.name,
            baseUrl: url,
            lang: s.contentLanguage.length == 1
                ? s.contentLanguage.first
                : 'all',
            iconUrl: s.logo ?? '',
            version: s.version,
            itemType: type,
            repo: url,
            scraper: jsonEncode(s.toJson()),
            sourceCodeUrl: Uri.parse(url).resolve(s.filename).toString(),
          ),
    ];
  }

  @override
  Stream<double> addRepo(String repoUrl, ItemType type) =>
      super.addRepo(normalizeManifestUrl(repoUrl), type);

  @override
  Future<NuvioSource> download(NuvioSource source) async {
    final code = await fetchText(source.sourceCodeUrl!);
    await NuvioScraperStore.saveCode(source.id!, code);
    return source;
  }

  @override
  Future<void> uninstallSource(Source source) async {
    await super.uninstallSource(source);
    await NuvioScraperStore.deleteCode(source.id!);
  }

  @override
  NuvioSource Function(Map<String, dynamic>) get sourceFromJson =>
      NuvioSource.fromJson;

  @override
  (Type, SourceMethods Function(Source)) get sourceMethodFactories => (
    NuvioSource,
    (source) {
      final s = source as NuvioSource;
      final entry = Map<String, dynamic>.from(jsonDecode(s.scraper!) as Map)
        // The stored script and settings are keyed by the unique source id.
        ..['id'] = s.id;
      final scraper = PluginScraper.fromJson(entry, repositoryUrl: s.repo ?? '')
        ..sourceUrl = s.sourceCodeUrl;
      return NuvioPluginSourceMethods(s, scraper, repositoryUrl: s.repo);
    },
  );

  @override
  Set<String> get schemes => {'nuvio'};
}
