import 'package:http/http.dart' as http;

import '../../Extensions/Extensions.dart';
import '../../Logger.dart';
import '../../Models/Source.dart';
import '../../Network/MClient.dart';
import 'JsonRepoBackend.dart';
import 'SimpleInstalledSourceStore.dart';

/// Shared install / update logic for backends whose sources are listed by a
/// JSON index and installed by storing their script or manifest (Stremio,
/// Nuvio, Seanime).
abstract class ScriptRepoExtensions<T extends Source> extends Extension
    with SimpleInstalledSourceStore<T>, JsonRepoBackend {
  final http.Client client = MClient.init();

  @override
  http.Client get repoClient => client;

  @override
  bool get supportsNovel => false;

  /// Downloads whatever [source] needs to run and stores it on the object.
  Future<T> download(T source);

  Future<String> fetchText(String url) async {
    final res = await client.get(Uri.parse(url));
    if (res.statusCode != 200) {
      throw Exception('Download failed (HTTP ${res.statusCode}): $url');
    }
    return res.body;
  }

  @override
  Future<void> fetchAnimeExtensions() async {
    await super.fetchAnimeExtensions();
    anime.available.value = await fetchExtensions(ItemType.anime);
  }

  @override
  Future<void> fetchMangaExtensions() async {
    await super.fetchMangaExtensions();
    if (!supportsManga) return;
    manga.available.value = await fetchExtensions(ItemType.manga);
  }

  @override
  Future<void> fetchInstalledAnimeExtensions() async {
    await super.fetchInstalledAnimeExtensions();
    anime.installed.value = loadInstalled(ItemType.anime);
  }

  @override
  Future<void> fetchInstalledMangaExtensions() async {
    await super.fetchInstalledMangaExtensions();
    if (!supportsManga) return;
    manga.installed.value = loadInstalled(ItemType.manga);
  }

  void _publish(ItemType type, List<T> installed) {
    saveInstalled(installed, type);
    state(type).installed.value = List.unmodifiable(installed);
    final ids = installed.map((e) => e.id).toSet();
    final raw = state(type).rawAvailable.value;
    state(type).available.value = List.unmodifiable(
      raw.where((e) => !ids.contains(e.id)),
    );
    detectUpdates(raw, type);
  }

  @override
  Stream<double> installSource(Source source) => progressStream((_) async {
    final type = source.itemType!;
    try {
      final ready = await download(source as T);
      final installed = loadInstalled(type)
        ..removeWhere((e) => e.id == ready.id)
        ..add(ready);
      _publish(type, installed);
    } catch (e) {
      Logger.log('$name: install failed for ${source.id}: $e');
      rethrow;
    }
  });

  @override
  Stream<double> updateSource(Source source) => progressStream((_) async {
    final type = source.itemType!;
    // The index entry carries the new version and script location.
    final latest = state(type).rawAvailable.value
        .whereType<Source>()
        .where((e) => e.id == source.id)
        .firstOrNull;
    final ready = await download((latest ?? source) as T);
    ready.hasUpdate = false;
    final installed = loadInstalled(type);
    final index = installed.indexWhere((e) => e.id == source.id);
    if (index == -1) return;
    installed[index] = ready;
    _publish(type, installed);
  });

  @override
  Future<void> uninstallSource(Source source) async {
    final type = source.itemType!;
    final installed = loadInstalled(type)
      ..removeWhere((e) => e.id == source.id);
    _publish(type, installed);
  }

  @override
  void detectUpdates(List<Source> available, ItemType type) {
    final installed = loadInstalled(type);
    if (installed.isEmpty || available.isEmpty) return;

    final repoMap = {for (final s in available) s.id: s};
    var changed = false;

    for (final inst in installed) {
      final repo = repoMap[inst.id];
      if (repo == null) continue;
      final newer =
          compareVersions(repo.version ?? '0', inst.version ?? '0') > 0;
      if (newer == (inst.hasUpdate ?? false)) continue;
      inst
        ..hasUpdate = newer
        ..versionLast = newer ? repo.version : inst.versionLast;
      changed = true;
    }

    if (changed) {
      saveInstalled(installed, type);
      state(type).installed.value = List.unmodifiable(installed);
    }
  }

  @override
  void handleSchemes(Uri uri) {
    final url = uri.queryParameters['url'];
    if (url == null || url.isEmpty) return;
    addRepo(url, ItemType.anime).drain<void>().catchError((Object e) {
      Logger.log('$name: could not add repo $url: $e');
    });
  }
}
