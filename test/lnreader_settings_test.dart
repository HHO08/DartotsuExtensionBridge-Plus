import 'package:dartotsu_extension_bridge/Services/LnReader/LnReaderWorker.dart';
import 'package:flutter_test/flutter_test.dart';

const _plugin = r'''
const lib = require('@libs/storage');
class Komga {
  site = lib.storage.get('url') || '';
  pluginSettings = {url: {label: 'URL', value: '', type: 'Text'}};
}
exports.default = new Komga();
''';

void main() {
  test('saved plugin settings survive a restart of the plugin', () async {
    final store = <String, String?>{};
    LnReaderWorker.readStore = (key) => store[key];
    LnReaderWorker.writeStore = (key, value) => store[key] = value;
    LnReaderWorker.logSink = (_) {};

    final first = await LnReaderWorker.spawn(sourceId: 'k', code: _plugin);
    await first.setPreference('url', 'http://komga.local');
    await first.dispose();

    final second = await LnReaderWorker.spawn(sourceId: 'k', code: _plugin);
    final settings = await second.settings() as Map;
    expect((settings['url'] as Map)['value'], 'http://komga.local');
    await second.dispose();
  });
}
