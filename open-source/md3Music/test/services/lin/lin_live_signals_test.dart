import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/data/repositories/candidate_pool.dart';
import 'package:md3music/services/lin/lin_metrics.dart';

Song _song({required String id, required String tag}) => Song(
  id: id,
  title: '晴天',
  artist: '周杰伦',
  album: '叶惠美',
  duration: const Duration(seconds: 269),
  isOnline: true,
  sourceTag: tag,
);

void main() {
  test('候选池新增/清空会通知页面刷新', () {
    CandidatePool.instance.clear();
    final before = CandidatePool.revision.value;
    final base = _song(id: 'kg1', tag: 'lin:kg:kg');
    final cand = _song(id: 'kw1', tag: 'lin:kw:kw');
    final verdict = CandidatePool.instance.add(base, cand);
    expect(verdict, isNot(CandidateVerdict.reject));
    expect(CandidatePool.revision.value, greaterThan(before));
    expect(CandidatePool.instance.snapshot().entryCount, 1);

    final beforeClear = CandidatePool.revision.value;
    CandidatePool.instance.clear();
    expect(CandidatePool.revision.value, greaterThan(beforeClear));
  });

  test('播放取链指标更新会通知页面刷新', () {
    final before = LinMetrics.revision.value;
    LinMetrics.instance.record(
      source: 'builtin:fish',
      platform: 'kg',
      ok: true,
      elapsedMs: 1200,
    );
    expect(LinMetrics.revision.value, greaterThan(before));
    expect(LinMetrics.instance.snapshot().sampleCount, greaterThan(0));

    final beforeReset = LinMetrics.revision.value;
    LinMetrics.instance.reset();
    expect(LinMetrics.revision.value, greaterThan(beforeReset));
  });
}
