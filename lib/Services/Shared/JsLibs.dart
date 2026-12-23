import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_qjs/flutter_qjs.dart';

/// JavaScript libraries bundled in assets/js.
abstract final class JsLibs {
  static Future<String> source(String file) => rootBundle.loadString(
    'packages/dartotsu_extension_bridge/assets/js/$file',
  );

  /// Real cheerio as `globalThis.cheerio`, only for code that parses HTML.
  static Future<void> addCheerio(JavascriptRuntime runtime, String code) async {
    if (!code.contains('cheerio') && !code.contains('LoadDoc')) return;
    runtime.evaluate(await source('cheerio.min.js'));
  }
}
