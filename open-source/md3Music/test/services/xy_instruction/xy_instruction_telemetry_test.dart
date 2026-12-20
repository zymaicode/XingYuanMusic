import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/playlist.dart';
import 'package:md3music/data/models/playlist_edit_snapshot.dart';
import 'package:md3music/data/repositories/local_playlist_repository.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_parser.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_service.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_telemetry.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xy_instruction_test_helpers.dart';

void main() {
  final repo = LocalPlaylistRepository.instance;
  final service = XyPlaylistInstructionService();
  late List<Map<String, Object?>> events;

  setUp(() async {
    events = <Map<String, Object?>>[];
    XyInstructionTelemetry.setDebugSink((name, fields) {
      events.add(<String, Object?>{'name': name, 'fields': fields});
    });
    SharedPreferences.setMockInitialValues(<String, Object>{});
    repo.invalidateCache();
    LocalPlaylistRepository.accountResolver = () => Playlist.guestAccount;
    LocalPlaylistRepository.showOtherAccounts = false;
    await repo.clear();
    repo.invalidateCache();
  });

  tearDown(() {
    XyInstructionTelemetry.setDebugSink(null);
  });

  Iterable<Map<String, Object?>> named(String name) =>
      events.where((e) => e['name'] == name);

  test('解析器埋点：记录开始/结束、耗时与错误路径，不记录原始输入或歌单名', () {
    const raw =
        '{"version":1,"intent":"x","ops":[{"op":"unknown","playlist":"绝密歌单"}]}';
    final result = const XyInstructionParser().parse(raw);
    expect(result.ok, isFalse);
    expect(named('playlist.instruction.parse.begin'), hasLength(1));
    final end = named('playlist.instruction.parse.end').single;
    final fields = end['fields']! as Map<String, Object?>;
    expect(fields['ok'], isFalse);
    expect(fields['len'], raw.length);
    expect(fields['errs'], greaterThan(0));
    expect(fields['paths'], contains('ops[0].op'));
    expect(fields.containsKey('ms'), isTrue);
    final encoded = jsonEncode(events);
    expect(encoded, isNot(contains('绝密歌单')));
    expect(encoded, isNot(contains('unknown')));
  });

  test('服务层全链路埋点：提示词/快照/计划/逐操作/预览/执行/撤销且不泄露歌单内容', () async {
    final a = await repo.create('绝密歌单A');
    await repo.addSong(
      a.id,
      testSong('1', title: '绝密晴天', artist: '绝密歌手', sourceTag: 'lx:kg:kg'),
    );
    final b = await repo.create('绝密歌单B');
    await repo.addSong(
      b.id,
      testSong('2', title: '绝密夜曲', artist: '绝密歌手', sourceTag: 'lx:kg:kg'),
    );
    events.clear();

    final prompt = await service.buildPrompt();
    expect(prompt, contains('绝密歌单A'));
    expect(named('playlist.instruction.prompt.build'), hasLength(1));
    expect(named('playlist.instruction.snapshot'), isNotEmpty);
    final promptFields =
        named('playlist.instruction.prompt.build').single['fields']!
            as Map<String, Object?>;
    expect(promptFields['ok'], isTrue);
    expect(promptFields['bytes'], greaterThan(0));
    expect(promptFields['playlists'], 2);

    final preview = await service.preview('''
{"version":1,"intent":"merge_playlists","ops":[{"op":"merge","sources":["绝密歌单A","绝密歌单B"],"target":"绝密结果","dedupe":true}]}
''');
    expect(preview.plan!.canApply, isTrue);
    expect(named('playlist.instruction.preview.begin'), hasLength(1));
    expect(named('playlist.instruction.preview.end'), hasLength(1));
    expect(named('playlist.instruction.plan.begin'), hasLength(1));
    expect(named('playlist.instruction.op'), hasLength(1));
    expect(named('playlist.instruction.plan.end'), hasLength(1));
    final planFields =
        named('playlist.instruction.plan.end').single['fields']!
            as Map<String, Object?>;
    expect(planFields['ok'], isTrue);
    expect(planFields['creates'], 1);
    expect(planFields['added'], 2);

    final result = await service.apply(preview.plan!);
    expect(named('playlist.instruction.apply.begin'), hasLength(1));
    expect(named('playlist.instruction.apply.end'), hasLength(1));
    await service.undo(result);
    expect(named('playlist.instruction.undo.begin'), hasLength(1));
    expect(named('playlist.instruction.undo.end'), hasLength(1));

    final encoded = jsonEncode(events);
    expect(encoded, isNot(contains('绝密')));
    expect(encoded, isNot(contains('merge_playlists')));
    expect(encoded, isNot(contains('lx:kg:kg')));
  });

  test('失败埋点：预览/执行校验失败与撤销无操作均有响应', () async {
    final preview = await service.preview('bad json');
    expect(preview.parseResult.ok, isFalse);
    expect(named('playlist.instruction.preview.end'), hasLength(1));
    final previewFields =
        named('playlist.instruction.preview.end').single['fields']!
            as Map<String, Object?>;
    expect(previewFields['ok'], isFalse);
    expect(previewFields['parse_ok'], isFalse);

    final dedupe = await service.preview('''
{"version":1,"intent":"noop","ops":[{"op":"dedupe","playlist":"不存在"}]}
''');
    expect(dedupe.plan!.ok, isFalse);
    expect(
      named('playlist.instruction.plan.end').last['fields']!
          as Map<String, Object?>,
      containsPair('ok', false),
    );
    await expectLater(
      () => service.apply(dedupe.plan!),
      throwsA(isA<PlaylistEditValidationException>()),
    );
    final applyFail =
        named('playlist.instruction.apply.fail').single['fields']!
            as Map<String, Object?>;
    expect(applyFail['stage'], 'validate');
    expect(applyFail['err'], 'plan_errors');
  });
}
