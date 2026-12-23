import 'dart:async';

/// Dart futures handed to an extension's JS. All of them are completed before
/// the engine is disposed, so nothing calls back into a freed runtime.
class PendingWork {
  final _open = <Completer<dynamic>, dynamic>{};
  final _timers = <Timer>[];

  Future<dynamic> track(Future<dynamic> work, dynamic fallback) {
    final completer = Completer<dynamic>();
    _open[completer] = fallback;
    work.catchError((Object _) => fallback).then((value) {
      if (_open.containsKey(completer)) {
        _open.remove(completer);
        completer.complete(value);
      }
    });
    return completer.future;
  }

  Future<dynamic> sleep(int milliseconds) {
    final slept = Completer<void>();
    _timers.add(Timer(Duration(milliseconds: milliseconds), slept.complete));
    return track(slept.future, null);
  }

  Future<void> close() async {
    for (final timer in _timers) {
      timer.cancel();
    }
    final open = Map.of(_open);
    _open.clear();
    open.forEach((completer, fallback) => completer.complete(fallback));
    await Future<void>.delayed(Duration.zero);
  }

  static const abortedResponse =
      '{"ok":false,"status":0,"statusText":"aborted","url":"","headers":{},'
      '"body":"","bodyBase64":""}';
}
