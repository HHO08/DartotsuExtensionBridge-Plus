import 'dart:convert';
import 'dart:io';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:dartotsu_extension_bridge/Services/Nuvio/NuvioPluginRuntime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';

void main() {
  late HttpServer server;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    DartotsuExtensionBridge.context = BridgeContext(
      isar: _NoIsar(),
      getDirectory: DartotsuExtensionBridge.defaultDirectory,
    );
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      if (req.uri.path == '/page') {
        req.response.write('<div class="v"><a href="/a.m3u8">720p</a></div>');
      } else {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': req.uri.path}));
      }
      await req.response.close();
    });
  });
  tearDownAll(() => server.close(force: true));

  String plugin(String base) => '''
const cheerio = require('cheerio');
async function getStreams(tmdbId, mediaType, season, episode) {
  const html = await (await fetch('$base/page')).text();
  const \$ = cheerio.load(html);
  const json = await (await fetch('$base/j')).json();
  const out = [];
  \$('.v a').each((i, el) => out.push({
    name: 'Test ' + json.ok, title: tmdbId + ' ' + mediaType + ' ' + season + 'x' + episode,
    url: '$base' + \$(el).attr('href'), quality: \$(el).text(),
  }));
  return out;
}
module.exports = { getStreams };
''';

  Future<void> run() async {
    final res = await NuvioPluginRuntime.executePlugin(
      code: plugin('http://127.0.0.1:${server.port}'),
      tmdbId: '42',
      mediaType: 'tv',
      season: 2,
      episode: 3,
      scraperId: 'fake',
      timeout: const Duration(seconds: 15),
    );
    expect(res, hasLength(1));
    expect(res.single.quality, '720p');
    expect(res.single.url, endsWith('/a.m3u8'));
    expect(res.single.title, '42 tv 2x3');
  }

  test('runs a scraper with fetch and cheerio', run);
  test('timers can be cancelled and outlive nothing', () async {
    final res = await NuvioPluginRuntime.executePlugin(
      code: '''
async function getStreams() {
  let fired = false;
  const id = setTimeout(() => { fired = true; }, 10);
  clearTimeout(id);
  await new Promise(r => setTimeout(r, 60));
  setTimeout(() => {}, 200);
  let ticks = 0;
  setInterval(() => ticks++, 5);
  await new Promise(r => setTimeout(r, 60));
  return [{ url: 'u', name: typeof id + ' ' + fired + ' ' + (ticks > 1) }];
}
module.exports = { getStreams };
''',
      tmdbId: '1',
      mediaType: 'movie',
      scraperId: 't',
      timeout: const Duration(seconds: 5),
    );
    expect(res.single.name, 'number false true');
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });

  test('a scraper that times out leaves nothing behind', () async {
    final res = await NuvioPluginRuntime.executePlugin(
      code: '''
module.exports = { getStreams: async function() {
  await new Promise(r => setTimeout(r, 1500));
  return [{ url: 'late' }];
} };
''',
      tmdbId: '1',
      mediaType: 'movie',
      scraperId: 't',
      timeout: const Duration(milliseconds: 300),
    );
    expect(res, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 1800));
  });

  test('runs again, and several at once', () async {
    await run();
    await Future.wait([run(), run(), run()]);
  });
}

class _NoIsar implements Isar {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
