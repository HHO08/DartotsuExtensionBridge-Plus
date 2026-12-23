import 'dart:convert';
import 'dart:io';

import 'package:dartotsu_extension_bridge/Models/DEpisode.dart';
import 'package:dartotsu_extension_bridge/Models/Source.dart';
import 'package:dartotsu_extension_bridge/Services/Stremio/Models/StremioManifest.dart';
import 'package:dartotsu_extension_bridge/Services/Stremio/StremioHttpClient.dart';
import 'package:dartotsu_extension_bridge/Services/Stremio/StremioSourceMethods.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';

/// Talks to the public Kitsu, Cinemeta and OpenSubtitles add-ons; streams come
/// from a local add-on so no torrent index is contacted.
void main() {
  late HttpServer server;
  final asked = <String>[];
  late StremioManifest streams;
  final source = Source(id: 's', name: 's', itemType: ItemType.anime);

  Future<StremioManifest> manifest(String url) async => StremioManifest.fromJson(
    jsonDecode(await StremioHttpClient.get(url)) as Map<String, dynamic>,
    transportUrl: url,
  );

  setUpAll(() async {
    DartotsuExtensionBridge.context = BridgeContext(
      isar: _NoIsar(),
      getDirectory: DartotsuExtensionBridge.defaultDirectory,
    );
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      asked.add(req.uri.path);
      final Object body = req.uri.path == '/manifest.json'
          ? {
              'id': 'local',
              'name': 'Local',
              'version': '1',
              'types': ['movie', 'series', 'anime'],
              'resources': [
                {
                  'name': 'stream',
                  'types': ['movie', 'series', 'anime'],
                  'idPrefixes': ['tt', 'kitsu'],
                },
              ],
              'catalogs': [],
            }
          : {
              'streams': [
                {
                  'name': 'Local\n1080p',
                  'title': 'Show S01E02',
                  'infoHash': 'ABCDEF0123456789ABCDEF0123456789ABCDEF01',
                  'fileIdx': 1,
                  'sources': ['tracker:udp://t.example:80/a', 'dht:abc'],
                  'behaviorHints': {'filename': 'Show - 02.mkv'},
                },
                {
                  'name': 'Web',
                  'url': 'https://example.com/v.mp4',
                  'behaviorHints': {
                    'proxyHeaders': {
                      'request': {'Referer': 'https://example.com/'},
                    },
                  },
                },
                {'name': 'Page', 'externalUrl': 'https://example.com'},
              ],
            };
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(body));
      await req.response.close();
    });
    streams = await manifest('http://127.0.0.1:${server.port}/manifest.json');
  });
  tearDownAll(() => server.close(force: true));

  test('catalog add-on: feeds, paging, search, detail, streams', () async {
    final kitsu = await manifest(
      'https://anime-kitsu.strem.fun/manifest.json',
    );
    final methods = StremioSourceMethods(
      source,
      kitsu,
      allInstalledManifests: () => [kitsu, streams],
    );
    final first = await methods.getPopular(1);
    final second = await methods.getPopular(2);
    print('kitsu popular ${first.list.length} ${first.list.first.url}');
    expect(first.list, isNotEmpty);
    expect(first.list.first.url, startsWith('stremio:'));
    expect(second.list, isNotEmpty);
    expect(second.list.first.url, isNot(first.list.first.url));
    expect((await methods.getLatestUpdates(1)).list, isNotEmpty);

    final found = await methods.search('attack on titan', 1, []);
    print('kitsu search ${found.list.map((m) => m.title).take(4).toList()}');
    final detail = await methods.getDetail(found.list.first);
    print('episodes ${detail.episodes!.length} ${detail.episodes!.first.url}');
    expect(detail.episodes!.length, greaterThan(10));

    // Kitsu has no streams of its own: the installed stream add-on is used.
    final videos = await methods.getVideoList(detail.episodes![1]);
    expect(videos, hasLength(2));
    expect(videos.first.quality, 'Local 1080p');
    expect(videos.first.url, contains('tr=udp%3A%2F%2Ft.example%3A80%2Fa'));
    expect(videos.first.url, isNot(contains('dht')));
    expect(videos.first.url, isNot(contains('tracker%3A')));
    expect(videos.first.url, contains('&so=1&x.fn=Show%20-%2002.mkv'));
    expect(videos.last.headers!['Referer'], 'https://example.com/');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('stream-only add-on: anime from Cinemeta, movies and series', () async {
    final methods = StremioSourceMethods(
      source,
      streams,
      allInstalledManifests: () => [streams],
    );
    final popular = await methods.getPopular(1);
    print('fallback popular ${popular.list.map((m) => m.title).take(6)}');
    expect(popular.list.length, greaterThan(20));
    expect((await methods.getLatestUpdates(1)).list, isNotEmpty);

    final found = await methods.search('spirited away', 1, []);
    final film = found.list.firstWhere((m) => m.url!.contains(':movie:'));
    final detail = await methods.getDetail(film);
    expect(detail.episodes, hasLength(1));
    asked.clear();
    await methods.getVideoList(detail.episodes!.single);
    expect(asked.single, startsWith('/stream/movie/tt'));

    // Entries saved by the previous release kept only the id.
    asked.clear();
    await methods.getVideoList(
      DEpisode(url: 'tt2560140:1:1', episodeNumber: '1'),
    );
    expect(asked.single, '/stream/anime/tt2560140%3A1%3A1.json');
  }, timeout: const Timeout(Duration(minutes: 3)));
}

class _NoIsar implements Isar {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
