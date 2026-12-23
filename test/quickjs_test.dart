import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('strings of every internal form cross the bridge intact', () {
    final r = getJavascriptRuntime();
    for (final n in [100, 1000, 70000]) {
      final o = r.evaluate('var s = "a".repeat($n); s + "b" + s').rawResult;
      expect((o as String).length, 2 * n + 1);
    }
    final echo = r.evaluate('(c) => c').rawResult as JSInvokable;
    for (final s in ['é ñ مرحبا 😀', 'a\u0000b', 'x' * 100000]) {
      expect(echo.invoke([s]), s);
    }
    expect(r.evaluate('123n').rawResult, BigInt.from(123));
  });
}
