// [XY] A single dispatch budget covers both tiers and the URL probe.
import 'dart:async';

enum XyAttemptState { failed, winner, superseded, timeout }

class XySourceRace<T extends Object> {
  final _result = Completer<T?>();
  final _pending = <String, Stopwatch>{};
  final attempts = <String, ({XyAttemptState state, int ms})>{};
  Timer? _deadline;
  Timer? _backup;
  bool backupStarted = false;
  bool timedOut = false;
  bool get closed => _result.isCompleted;

  // Timers can run late when the application resumes from suspension.
  void expire() => _finish(null, timeout: true);

  Future<T?> run({
    required List<String> primary,
    required List<String> backup,
    required Duration delay,
    required Duration budget,
    required Future<T?> Function(String) attempt,
  }) {
    if (budget <= Duration.zero) {
      _finish(null, timeout: true);
      return _result.future;
    }
    _deadline = Timer(budget, expire);

    late void Function() startBackup;
    Future<void> launch(String id) async {
      if (closed) return;
      _pending[id] = Stopwatch()..start();
      T? value;
      try {
        value = await Future.sync(() => attempt(id));
      } catch (_) {
        // A single throwing adapter must not cancel the remaining candidates.
        value = null;
      }
      if (closed) return;
      _record(
        id,
        value == null ? XyAttemptState.failed : XyAttemptState.winner,
      );
      if (value != null) {
        _finish(value);
      } else if (_pending.isEmpty) {
        if (!backupStarted && backup.isNotEmpty) {
          startBackup();
        } else {
          _finish(null);
        }
      }
    }

    startBackup = () {
      if (closed || backupStarted) return;
      _backup?.cancel();
      backupStarted = backup.isNotEmpty;
      for (final id in backup) {
        unawaited(launch(id));
      }
      if (_pending.isEmpty) _finish(null);
    };
    if (backup.isNotEmpty) _backup = Timer(delay, startBackup);
    for (final id in primary) {
      unawaited(launch(id));
    }
    if (primary.isEmpty) startBackup();
    return _result.future;
  }

  void _record(String id, XyAttemptState state) {
    attempts[id] = (state: state, ms: _pending.remove(id)!.elapsedMilliseconds);
  }

  void _finish(T? value, {bool timeout = false}) {
    if (closed) return;
    _deadline?.cancel();
    _backup?.cancel();
    timedOut = timeout;
    for (final id in _pending.keys.toList()) {
      _record(id, timeout ? XyAttemptState.timeout : XyAttemptState.superseded);
    }
    _result.complete(value);
  }
}
