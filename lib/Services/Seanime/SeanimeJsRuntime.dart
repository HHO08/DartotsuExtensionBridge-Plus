import 'dart:async';
import 'dart:convert';
import 'package:flutter_qjs/flutter_qjs.dart';
import '../../Logger.dart';
import '../Nuvio/Bridges/CryptoBridge.dart';
import '../Nuvio/Bridges/FetchBridge.dart';
import '../Nuvio/NuvioJsPolyfills.dart';
import '../Shared/JsLibs.dart';
import '../Shared/PendingWork.dart';

class SeanimeJsRuntime {
  static String _parseUrl(String url, String base) {
    try {
      final uri = base.isNotEmpty
          ? Uri.parse(base).resolve(url)
          : Uri.parse(url);
      return jsonEncode({
        'href': uri.toString(),
        'protocol': uri.scheme.isNotEmpty ? '${uri.scheme}:' : '',
        'host': uri.host + (uri.hasPort ? ':${uri.port}' : ''),
        'hostname': uri.host,
        'port': uri.hasPort ? uri.port.toString() : '',
        'pathname': uri.path.isNotEmpty ? uri.path : '/',
        'search': uri.hasQuery ? '?${uri.query}' : '',
        'hash': uri.hasFragment ? '#${uri.fragment}' : '',
        'origin': uri.origin,
      });
    } catch (_) {
      return jsonEncode({
        'href': url,
        'protocol': '',
        'host': '',
        'hostname': '',
        'port': '',
        'pathname': '',
        'search': '',
        'hash': '',
        'origin': '',
      });
    }
  }

  static void _freeJs(dynamic ref) {
    if (ref is! JSRef) return;
    ref.destroy();
  }

  static final _stripped = <String, String>{};

  /// Seanime extensions are TypeScript; Sucrase (bundled) removes the types.
  static Future<String> stripTypeScript(String code) async {
    final cached = _stripped[code];
    if (cached != null) return cached;
    final sucrase = await JsLibs.source('sucrase.min.js');
    final runtime = getJavascriptRuntime();
    try {
      runtime.evaluate(sucrase);
      final strip =
          runtime.evaluate('globalThis.__stripTypes').rawResult as JSInvokable;
      try {
        return _stripped[code] = strip.invoke([code]) as String;
      } finally {
        _freeJs(strip);
      }
    } catch (e) {
      Logger.log('Seanime: could not strip TypeScript: $e');
      return code;
    } finally {
      try {
        runtime.dispose();
      } catch (_) {}
    }
  }

  static const String _seanimeShims = '''
// Seanime's document API: like cheerio, except length() is a method, map()
// returns a plain array and every callback receives a wrapped selection.
globalThis.LoadDoc = function(html) {
  const c = globalThis.cheerio.load(html);
  const unwrap = x => (x && x.__selection) ? x.__selection : x;
  const wrap = function(s) {
    const item = el => wrap(c(el));
    const api = {
      __selection: s,
      length: () => s.length,
      text: () => s.text(),
      html: () => s.html(),
      attr: name => s.attr(name),
      attrs: () => Object.assign({}, s.length ? s[0].attribs : {}),
      data: name => s.data(name),
      val: () => s.val(),
      hasClass: name => s.hasClass(name),
      is: x => s.is(unwrap(x)),
      each: fn => { s.toArray().forEach((el, i) => fn(i, item(el))); return api; },
      map: fn => s.toArray().map((el, i) => fn(i, item(el))),
      filter: x => wrap(typeof x === 'function'
        ? s.filter((i, el) => x(i, item(el)))
        : s.filter(unwrap(x))),
      toArray: () => s.toArray().map(item)
    };
    for (const name of ['find', 'parent', 'parents', 'parentsUntil', 'closest',
        'children', 'contents', 'next', 'nextAll', 'nextUntil', 'prev', 'prevAll',
        'prevUntil', 'siblings', 'eq', 'first', 'last', 'slice', 'not', 'has', 'add']) {
      api[name] = (...args) => wrap(s[name](...args.map(unwrap)));
    }
    return api;
  };
  const \$ = (selector, context) => (selector && selector.__selection)
    ? selector
    : wrap(c(selector, unwrap(context)));
  \$.html = x => x ? c.html(unwrap(x)) : c.html();
  return \$;
};
globalThis.Doc = function(html) {
  return globalThis.LoadDoc(html)('html');
};
globalThis.\$sleep = ms => new Promise(done => setTimeout(done, ms));
// Seanime's fetch: text() and json() return the value itself, not a promise,
// and headers is a plain object. `await` still works on both.
globalThis.fetch = async function(url, options) {
  options = options || {};
  const method = (options.method || 'GET').toUpperCase();
  const headers = __normalize_fetch_headers(options.headers);
  const body = __normalize_fetch_body(options.body);
  const parsed = JSON.parse(await __native_fetch(String(url), method,
    JSON.stringify(headers), body.kind, body.value, options.redirect !== 'manual'));
  const out = {};
  const cookies = {};
  for (const name in parsed.headers) {
    const value = parsed.headers[name];
    out[name] = value;
    out[name.replace(/(^|-)([a-z])/g, (m, dash, letter) => dash + letter.toUpperCase())] = value;
    if (name === 'set-cookie') {
      for (const cookie of String(value).split(/,(?=\\s*[^;,=\\s]+=)/)) {
        const pair = cookie.split(';')[0];
        const at = pair.indexOf('=');
        if (at > 0) cookies[pair.slice(0, at).trim()] = pair.slice(at + 1).trim();
      }
    }
  }
  Object.defineProperty(out, 'get', { value: name => parsed.headers[String(name).toLowerCase()] || null });
  return {
    ok: parsed.ok,
    status: parsed.status,
    statusText: parsed.statusText,
    method: method,
    url: parsed.url,
    headers: out,
    rawHeaders: parsed.headers,
    cookies: cookies,
    redirected: parsed.url !== String(url),
    contentType: parsed.headers['content-type'] || '',
    contentLength: (parsed.body || '').length,
    text: () => parsed.body,
    json: () => JSON.parse(parsed.body),
    arrayBuffer: () => __fetch_base64_to_bytes(parsed.bodyBase64).slice().buffer
  };
};
globalThis.\$isOffline = function() {
  return false;
};
globalThis.\$toString = function(v) {
  if (v === null || v === undefined) return '';
  return String(v);
};
globalThis.\$getUserPreference = function(key) {
  try {
    const prefs = JSON.parse(__get_user_prefs());
    return prefs[key];
  } catch (_) {
    return undefined;
  }
};
if (typeof globalThis.Buffer === 'undefined') {
  const wrap = function(bytes) {
    bytes.toString = function(encoding) {
      const binary = Array.from(this, b => String.fromCharCode(b)).join('');
      if (encoding === 'base64') return btoa(binary);
      if (encoding === 'hex') return Array.from(this, b => b.toString(16).padStart(2, '0')).join('');
      if (encoding === 'binary' || encoding === 'latin1') return binary;
      return decodeURIComponent(escape(binary));
    };
    return bytes;
  };
  const fromBinary = text => wrap(Uint8Array.from(text, c => c.charCodeAt(0)));
  globalThis.Buffer = {
    isBuffer: value => false,
    from: function(value, encoding) {
      if (typeof value !== 'string') return wrap(new Uint8Array(value));
      if (encoding === 'base64') return fromBinary(atob(value.replace(/-/g, '+').replace(/_/g, '/')));
      if (encoding === 'hex') return wrap(Uint8Array.from(value.match(/../g) || [], h => parseInt(h, 16)));
      if (encoding === 'binary' || encoding === 'latin1') return fromBinary(value);
      return fromBinary(unescape(encodeURIComponent(value)));
    }
  };
}
globalThis.\$store = {
  _data: {},
  get: function(key) { return this._data[key]; },
  set: function(key, val) { this._data[key] = val; },
  remove: function(key) { delete this._data[key]; },
  clear: function() { this._data = {}; }
};
''';

  static Future<dynamic> invokeMethod({
    required String sourceId,
    required String payload,
    required String methodName,
    List<dynamic> args = const [],
    Map<String, dynamic>? userPrefs,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final runtime = getJavascriptRuntime();
    final resultCompleter = Completer<dynamic>();
    Timer? jobTimer;
    final pending = PendingWork();

    try {
      final setToGlobal =
          runtime.evaluate('(key, val) => { this[key] = val; }').rawResult
              as JSInvokable;

      setToGlobal.invoke(['__get_scraper_id', () => sourceId]);
      setToGlobal.invoke([
        '__get_scraper_settings',
        () => jsonEncode(userPrefs ?? {}),
      ]);
      setToGlobal.invoke([
        '__get_user_prefs',
        () => jsonEncode(userPrefs ?? {}),
      ]);
      setToGlobal.invoke(['__get_tmdb_api_key', () => '']);
      setToGlobal.invoke(['__get_call_args', () => jsonEncode(args)]);
      setToGlobal.invoke([
        '__capture_result',
        (dynamic res) {
          if (!resultCompleter.isCompleted) {
            resultCompleter.complete(res);
          }
        },
      ]);

      setToGlobal.invoke([
        '__native_fetch',
        (
          dynamic url,
          dynamic method,
          dynamic headers,
          dynamic kind,
          dynamic val,
          dynamic red,
        ) => pending.track(
          FetchBridge.executeFetch(
            url?.toString() ?? '',
            method?.toString() ?? 'GET',
            headers?.toString() ?? '{}',
            kind?.toString() ?? 'NONE',
            val?.toString() ?? '',
            red == true,
            // Seanime itself allows slow sites; its providers expect that.
            timeout: const Duration(seconds: 25),
          ),
          PendingWork.abortedResponse,
        ),
      ]);
      setToGlobal.invoke([
        '__native_sleep',
        (dynamic ms) => pending.sleep(ms is num ? ms.toInt() : 0),
      ]);
      setToGlobal.invoke([
        '__crypto_digest_hex_raw',
        (dynamic algo, dynamic hex) =>
            CryptoBridge.digest(algo?.toString() ?? '', hex?.toString() ?? ''),
      ]);
      setToGlobal.invoke([
        '__crypto_hmac_hex_raw',
        (dynamic algo, dynamic key, dynamic hex) => CryptoBridge.hmac(
          algo?.toString() ?? '',
          key?.toString() ?? '',
          hex?.toString() ?? '',
        ),
      ]);
      setToGlobal.invoke([
        '__crypto_pbkdf2_hex',
        (
          dynamic pass,
          dynamic salt,
          dynamic iter,
          dynamic keySize,
          dynamic algo,
        ) => CryptoBridge.pbkdf2(
          pass?.toString() ?? '',
          salt?.toString() ?? '',
          int.tryParse(iter?.toString() ?? '') ?? 1000,
          int.tryParse(keySize?.toString() ?? '') ?? 256,
          algo?.toString() ?? 'SHA-256',
        ),
      ]);
      setToGlobal.invoke([
        '__crypto_aes_encrypt_hex',
        (dynamic mode, dynamic key, dynamic iv, dynamic data) =>
            CryptoBridge.aesEncrypt(
              mode?.toString() ?? '',
              key?.toString() ?? '',
              iv?.toString() ?? '',
              data?.toString() ?? '',
            ),
      ]);
      setToGlobal.invoke([
        '__crypto_aes_decrypt_hex',
        (dynamic mode, dynamic key, dynamic iv, dynamic data) =>
            CryptoBridge.aesDecrypt(
              mode?.toString() ?? '',
              key?.toString() ?? '',
              iv?.toString() ?? '',
              data?.toString() ?? '',
            ),
      ]);
      setToGlobal.invoke([
        '__crypto_get_random_values_hex',
        (dynamic len) => CryptoBridge.getRandomValues(
          int.tryParse(len?.toString() ?? '') ?? 16,
        ),
      ]);
      setToGlobal.invoke([
        '__crypto_utf8_to_hex',
        (dynamic str) => CryptoBridge.utf8ToHex(str?.toString() ?? ''),
      ]);
      setToGlobal.invoke([
        '__crypto_hex_to_utf8',
        (dynamic hex) => CryptoBridge.hexToUtf8(hex?.toString() ?? ''),
      ]);
      setToGlobal.invoke([
        '__parse_url',
        (dynamic url, dynamic base) =>
            _parseUrl(url?.toString() ?? '', base?.toString() ?? ''),
      ]);
      _freeJs(setToGlobal);

      var jsPayload = await stripTypeScript(payload);
      (userPrefs ?? {}).forEach((key, value) {
        jsPayload = jsPayload.replaceAll('{{$key}}', '$value');
      });

      final fullScript =
          '''
${NuvioJsPolyfills.staticPolyfillCode}
$_seanimeShims
var module = { exports: {} };
var exports = module.exports;
$jsPayload
(async function() {
  try {
    var ProviderCtor = (typeof Provider === 'function')
      ? Provider
      : (globalThis.Provider || (module.exports && module.exports.Provider) || (typeof module.exports === 'function' ? module.exports : null));
    if (typeof ProviderCtor !== 'function') {
      __capture_result(JSON.stringify({ __error: 'Provider class not found' }));
      return;
    }
    var instance = new ProviderCtor();
    if (!instance || typeof instance['$methodName'] !== 'function') {
      __capture_result(JSON.stringify({ __error: 'Method $methodName not found on Provider' }));
      return;
    }
    var callArgs = JSON.parse(__get_call_args());
    var out = await instance['$methodName'].apply(instance, callArgs);
    __capture_result(JSON.stringify({ __ok: true, data: out === undefined ? null : out }));
  } catch (e) {
    __capture_result(JSON.stringify({ __error: (e && e.message ? e.message : String(e)) + (e && e.stack ? ' | ' + e.stack : '') }));
  }
})();
''';

      await JsLibs.addCheerio(runtime, jsPayload);
      final evalResult = runtime.evaluate(fullScript);
      if (evalResult.isError) {
        final errStr = evalResult.stringResult;
        final m = RegExp(r'<eval>:(\d+)').firstMatch(errStr);
        if (m != null) {
          final lineNo = int.tryParse(m.group(1) ?? '') ?? 0;
          final lines = fullScript.split('\n');
          if (lineNo > 0 && lineNo <= lines.length) {
            final start = (lineNo - 2).clamp(0, lines.length - 1);
            final end = (lineNo + 1).clamp(0, lines.length);
            Logger.log(
              'Seanime[$sourceId] JS error context:\n${lines.sublist(start, end).join('\n')}',
            );
          }
        }
        throw Exception('JS compile/eval error: $errStr');
      }

      jobTimer = Timer.periodic(const Duration(milliseconds: 10), (_) {
        try {
          runtime.executePendingJob();
        } catch (_) {}
      });

      final raw = await resultCompleter.future.timeout(
        timeout,
        onTimeout: () =>
            jsonEncode({'__error': 'Seanime JS timeout on $methodName'}),
      );

      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is Map && decoded['__error'] != null) {
        Logger.log(
          'SeanimeJsRuntime[$sourceId].$methodName error: ${decoded['__error']}',
        );
        throw Exception(decoded['__error'].toString());
      }
      if (decoded is Map && decoded['__ok'] == true) {
        return decoded['data'];
      }
      return decoded;
    } finally {
      jobTimer?.cancel();
      try {
        runtime.evaluate('globalThis.__plugin_dead = true;');
      } catch (_) {}
      await pending.close();
      try {
        runtime.executePendingJob();
      } catch (_) {}
      try {
        runtime.evaluate('''
          if (typeof FLUTTER_NATIVEJS_PENDING_PROMISES !== 'undefined') {
            FLUTTER_NATIVEJS_PENDING_PROMISES = {};
          }
          delete globalThis.FLUTTER_NATIVEJS_PENDING_PROMISES;
          delete globalThis.FLUTTER_NATIVEJS_REGISTER_PROMISE;
          delete globalThis.FLUTTER_NATIVEJS_CLEAN_PROMISE;
          delete globalThis.FLUTTER_NATIVEJS_IS_PENDING_PROMISE;
          delete globalThis.FLUTTER_NATIVEJS_IS_FULLFILLED_PROMISE;
          delete globalThis.FLUTTER_NATIVEJS_IS_REJECTED_PROMISE;
          delete globalThis.FLUTTER_NATIVEJS_MakeQuerablePromise;
          delete globalThis.\$store;
          delete globalThis.\$getUserPreference;
          delete globalThis.\$isOffline;
          delete globalThis.\$toString;
          delete globalThis.LoadDoc;
          delete globalThis.Doc;
          delete globalThis.__get_scraper_id;
          delete globalThis.__get_scraper_settings;
          delete globalThis.__get_user_prefs;
          delete globalThis.__get_tmdb_api_key;
          delete globalThis.__get_call_args;
          delete globalThis.__capture_result;
          delete globalThis.__native_fetch;
          delete globalThis.__native_sleep;
          delete globalThis.__crypto_digest_hex_raw;
          delete globalThis.__crypto_hmac_hex_raw;
          delete globalThis.__crypto_pbkdf2_hex;
          delete globalThis.__crypto_aes_encrypt_hex;
          delete globalThis.__crypto_aes_decrypt_hex;
          delete globalThis.__crypto_get_random_values_hex;
          delete globalThis.__crypto_utf8_to_hex;
          delete globalThis.__crypto_hex_to_utf8;
          delete globalThis.__parse_url;
        ''');
      } catch (_) {}
      try {
        runtime.dispose();
      } catch (_) {}
    }
  }
}
