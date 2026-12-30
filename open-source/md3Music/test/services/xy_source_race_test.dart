import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/lin/xy_source_race.dart';
import 'package:md3music/services/lin/luolin_source_service.dart';

void main() {
  const delay = Duration(milliseconds: 350);
  const budget = Duration(seconds: 8);

  testWidgets('fast failure starts backup immediately and does not wait 8s', (
    tester,
  ) async {
    final race = XySourceRace<String>();
    final calls = <String>[];
    final result = race.run(
      primary: ['a', 'b'],
      backup: ['c', 'd'],
      delay: delay,
      budget: budget,
      attempt: (id) async {
        calls.add(id);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return null;
      },
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(calls, ['a', 'b', 'c', 'd']);
    expect(race.closed, isFalse);
    await tester.pump(const Duration(milliseconds: 20));
    expect(race.closed, isTrue);
    expect(await result, isNull);
    expect(race.timedOut, isFalse);
    await tester.pump(budget);
    expect(calls, hasLength(4));
  });

  testWidgets('a remaining primary can win without starting backups', (
    tester,
  ) async {
    final race = XySourceRace<String>();
    final second = Completer<String>();
    final result = race.run(
      primary: ['a', 'b'],
      backup: ['c'],
      delay: delay,
      budget: budget,
      attempt: (id) => id == 'a' ? throw StateError('failed') : second.future,
    );
    await tester.pump(const Duration(milliseconds: 349));
    expect(race.backupStarted, isFalse);
    second.complete('ok');
    await tester.pump();
    expect(await result, 'ok');
    await tester.pump(budget);
    expect(race.attempts.keys, ['a', 'b']);
    expect(race.attempts['a']?.state, XyAttemptState.failed);
  });

  testWidgets('a delayed backup wins once, slow primary is not a failure', (
    tester,
  ) async {
    final race = XySourceRace<String>();
    final slow = Completer<String>();
    final result = race.run(
      primary: ['a'],
      backup: ['b'],
      delay: delay,
      budget: budget,
      attempt: (id) async => id == 'a' ? slow.future : 'backup',
    );
    await tester.pump(delay);
    expect(race.closed, isTrue);
    expect(await result, 'backup');
    slow.complete('late');
    await tester.pump();
    expect(race.attempts['a']?.state, XyAttemptState.superseded);
    expect(race.attempts['b']?.state, XyAttemptState.winner);
  });

  testWidgets('deadline stops pending tasks and suppresses later launch', (
    tester,
  ) async {
    final race = XySourceRace<String>();
    final slow = Completer<String>();
    final result = race.run(
      primary: ['a'],
      backup: ['b'],
      delay: delay,
      budget: const Duration(milliseconds: 80),
      attempt: (_) => slow.future,
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(race.timedOut, isTrue);
    expect(await result, isNull);
    slow.complete('late');
    await tester.pump(budget);
    expect(race.attempts.keys, ['a']);
    expect(race.attempts['a']?.state, XyAttemptState.timeout);
  });

  test('no remaining budget means zero calls', () async {
    final race = XySourceRace<String>();
    var calls = 0;
    await race.run(
      primary: ['a'],
      backup: ['b'],
      delay: delay,
      budget: Duration.zero,
      attempt: (_) async {
        calls++;
        return null;
      },
    );
    expect(calls, 0);
    expect(race.timedOut, isTrue);
  });

  test('instant failure does not masquerade as no eligible source', () {
    const failed = LinResolveResult(
      platform: 'kg',
      quality: '128k',
      scriptId: '',
      elapsedMs: 1,
      exhausted: true,
      failure: LinFailKind.srv,
    );
    const missing = LinResolveResult(
      platform: 'kg',
      quality: '128k',
      scriptId: '',
      elapsedMs: 0,
      failure: LinFailKind.none,
    );
    expect(failed.sourceLevelFailure, isFalse);
    expect(missing.sourceLevelFailure, isTrue);
  });
}
