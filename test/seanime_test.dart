import 'dart:io';
import 'package:dartotsu_extension_bridge/Services/Seanime/SeanimeJsRuntime.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';

class _NoIsar implements Isar {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _provider = r'''
enum Kind { Sub = "sub" }
class Provider {
  private base: string = "{{domain}}";
  async search(opts: { query: string }): Promise<object[]> {
    const res = await fetch(this.base + "/list", { method: "POST", body: opts.query });
    const $ = LoadDoc(res.text());
    return $("ul li").map((i, li) => ({
      id: li.find("a").attr("href"),
      title: li.text().trim(),
      parent: li.parent().attr("id"),
      count: $("li").length(),
      kind: Kind.Sub,
      decoded: Buffer.from("2YXYsdit2KjYpw==", "base64").toString(),
    }));
  }
}
''';

void main() {
  late HttpServer server;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    DartotsuExtensionBridge.context = BridgeContext(
      isar: _NoIsar(),
      getDirectory: DartotsuExtensionBridge.defaultDirectory,
      onLog: (_, _) {},
    );
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((request) {
      // A POST answered with a redirect has to be followed.
      if (request.uri.path == '/list') {
        request.response
          ..statusCode = 301
          ..headers.set('location', '/moved');
      } else {
        request.response.write(
          '<ul id="shows">${'<li><a href="/a">One &amp; only</a></li>' * 40}</ul>',
        );
      }
      request.response.close();
    });
  });

  tearDownAll(() => server.close(force: true));

  test('runs a TypeScript provider with Seanime\'s APIs', () async {
    final result =
        await SeanimeJsRuntime.invokeMethod(
              sourceId: 'test',
              payload: _provider,
              methodName: 'search',
              args: [
                {'query': 'x'},
              ],
              userPrefs: {'domain': 'http://127.0.0.1:${server.port}'},
            )
            as List;
    expect(result.length, 40);
    expect(result.first, {
      'id': '/a',
      'title': 'One & only',
      'parent': 'shows',
      'count': 40,
      'kind': 'sub',
      'decoded': 'مرحبا',
    });
  });
}
