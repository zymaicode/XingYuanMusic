
// [Luolin] 落雪音源页可视化组件（2026-11-29，融合版设计落地）。
// 三大可视化：① 落雪源健康仪表 ② 音源健康度(矩阵+趋势曲线) ③ 逐歌候选池。
// 纯 Flutter 原生实现（CustomPainter + Material），无外部图表依赖（铁律10可逆）。
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../data/models/song.dart';
import '../data/repositories/candidate_pool.dart';
import '../services/lin/luolin_source_service.dart';

/// ① 落雪源健康总分环形仪表（渐变环+圆头+柔和空态）。
class LinHealthGauge extends StatelessWidget {
  final double score; // 0~100
  final String label;
  final String grade;
  final bool hasData; // 无数据时用中性色，不制造焦虑

  /// [XY] v0.2.3：探测是否已覆盖当前启用的全部源×平台。
  /// 巡检是逐组合推进的，未完成时只显示「探测中」，不展示半成品低分。
  final bool complete;
  final int online;
  final int combos;
  final int probed;
  final int available;

  /// 最近真实播放取链的成功率；与源池巡检分开显示，避免「能播却 19 分」的误解。
  final double? playbackRate;
  final int playbackSamples;

  const LinHealthGauge({
    super.key,
    required this.score,
    required this.label,
    required this.grade,
    this.hasData = true,
    this.complete = true,
    this.online = 0,
    this.combos = 0,
    this.probed = 0,
    this.available = 0,
    this.playbackRate,
    this.playbackSamples = 0,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showScore = hasData && complete;
    final color = !showScore
        ? cs.primary
        : score >= 80
        ? Colors.teal.shade700
        : score >= 60
        ? Colors.amber.shade700
        : cs.error;
    final coverage = hasData
        ? '已探测 $probed/$combos · $available 个可用'
        : '等待首次探测数据';
    final playLine = playbackRate != null && playbackSamples > 0
        ? '近 $playbackSamples 次播放成功率 ${(playbackRate! * 100).round()}%'
        : null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cs.surface, cs.surfaceContainerHighest.withValues(alpha: .30)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .45)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            height: 100,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  painter: _GaugePainter(
                    showScore ? score / 100 : 0,
                    color,
                    cs.surfaceContainerHighest,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      showScore ? score.round().toString() : '—',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    grade,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '落雪源状态',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '$online 源在线 · $combos 个源×平台',
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  coverage,
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                if (playLine != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    playLine,
                    style: TextStyle(
                      fontSize: 10,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  '调度器每 15 分钟自动巡检',
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 渐变环形仪表 painter（圆头 + 270° 弧 + 背景轨）。
class _GaugePainter extends CustomPainter {
  final double value; final Color color; final Color track;
  _GaugePainter(this.value, this.color, this.track);
  @override void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final start = 135.0, sweep = 270.0; // 底部开口的环
    final bg = Paint()..color = track..style = PaintingStyle.stroke..strokeWidth = 9..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(6), math.pi * start / 180, math.pi * sweep / 180, false, bg);
    if (value > 0) {
      final fg = Paint()
        ..shader = SweepGradient(startAngle: math.pi * start / 180,
          colors: [color.withValues(alpha: .55), color]).createShader(rect)
        ..style = PaintingStyle.stroke..strokeWidth = 9..strokeCap = StrokeCap.round;
      canvas.drawArc(rect.deflate(6), math.pi * start / 180,
        math.pi * sweep / 180 * value.clamp(0.0, 1.0), false, fg);
    }
  }
  @override bool shouldRepaint(covariant _GaugePainter old) => old.value != value || old.color != color;
}
class LinHealthStats extends StatelessWidget {
  final int online, combos, circuits, candidates;
  final bool hasData;
  const LinHealthStats({super.key, required this.online, required this.combos,
    required this.circuits, required this.candidates, this.hasData = true});
  @override Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget cell(String n, String l, Color c, {bool last = false}) => Expanded(child: Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 2),
      decoration: BoxDecoration(
        border: last ? null : Border(right: BorderSide(color: cs.outlineVariant.withValues(alpha: .35))),
      ),
      child: Column(children: [
        Text(n, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: c)),
        const SizedBox(height: 4),
        Text(l, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
      ])));
    final neutral = cs.onSurfaceVariant;
    return Container(
      decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .45))),
      child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Row(children: [
        cell(online.toString(), '在线源', cs.primary),
        cell(combos.toString(), '源×平台', hasData ? Colors.teal.shade700 : neutral),
        cell(circuits.toString(), '熔断', circuits > 0 ? cs.error : neutral),
        cell(candidates.toString(), '候选副本', candidates > 0 ? Colors.amber.shade700 : neutral, last: true),
      ])),
    );
  }
}
/// ② 趋势曲线（近 N 次成功率 sparkline）——一比一还原 HTML 的 SVG 曲线。
class LinTrendSparkline extends StatelessWidget {
  final List<double> history;
  final Color color;
  const LinTrendSparkline({super.key, required this.history, required this.color});
  @override Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (history.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(child: Text('趋势采集中…', style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant))));
    // 明确尺寸 + RepaintBoundary 隔离，避免嵌入滚动列表时渲染异常
    return RepaintBoundary(child: SizedBox(height: 44, width: double.infinity,
      child: CustomPaint(painter: _SparkPainter(history, color))));
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> data;
  final Color color;
  _SparkPainter(this.data, this.color);
  @override void paint(Canvas canvas, Size size) {
    final pts = <Offset>[];
    final n = data.length;
    // 数据点映射到整个宽度；1条数据时画成左→右的水平线（两个端点）
    final count = n == 1 ? 2 : n;
    for (var i = 0; i < count; i++) {
      final v = n == 1 ? data[0] : data[i];
      final x = count == 1 ? 0.0 : i * size.width / (count - 1);
      final y = size.height - 4 - v.clamp(0.0, 1.0) * (size.height - 8);
      pts.add(Offset(x, y));
    }
    // 渐变面积填充（HTML: area path + linearGradient opacity .5→0）
    final area = Path()..moveTo(pts.first.dx, size.height);
    for (final p in pts) { area.lineTo(p.dx, p.dy); }
    area..lineTo(pts.last.dx, size.height)..close();
    canvas.drawPath(area, Paint()..shader = LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [color.withValues(alpha: .32), color.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, 0, size.width, size.height)));
    // 折线（HTML: path stroke 2.4 round）
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) { line.lineTo(p.dx, p.dy); }
    canvas.drawPath(line, Paint()..color = color..strokeWidth = 2.4
      ..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    // 末端圆点（HTML: circle r=2.4）
    canvas.drawCircle(pts.last, 2.8, Paint()..color = color);
  }
  @override bool shouldRepaint(covariant _SparkPainter old) => old.data != data || old.color != color;
}
/// 平台健康度 chips（源×平台矩阵）。
class LinPlatformChips extends StatelessWidget {
  final List<String> declared; // 声明支持的全部平台
  final Map<String, LinHealthSnapshot> health; // 已探测的 platform -> 健康快照
  const LinPlatformChips({super.key, required this.declared, required this.health});
  @override Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (declared.isEmpty) return const SizedBox.shrink();
    return Row(children: declared.map((platform) {
      final h = health[platform];
      final probed = h != null && (h.totalOk + h.totalFail) > 0;
      final color = !probed ? cs.onSurfaceVariant
          : h.isOpen ? cs.error : h.successRate >= .8 ? Colors.teal.shade700
          : h.successRate >= .6 ? Colors.amber.shade700 : cs.error;
      final label = !probed ? '—' : h.isOpen ? '熔断' : (h.successRate * 100).round().toString();
      return Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(color: color.withValues(alpha: .10), borderRadius: BorderRadius.circular(9)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
          Text(platform, style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant)),
        ])));
    }).toList());
  }
}

/// ③ 逐歌候选池（可展开，显示该歌曲的每个候选副本评分/来源）。
class LinSongCandidatePool extends StatefulWidget {
  final List<RecordingSummary> recordings;
  final List<CandidateEntry> Function(String id) candidatesFor;
  const LinSongCandidatePool({super.key, required this.recordings, required this.candidatesFor});
  @override State<LinSongCandidatePool> createState() => _LinSongCandidatePoolState();
}
class _LinSongCandidatePoolState extends State<LinSongCandidatePool> {
  final Set<String> _open = {};
  @override Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (widget.recordings.isEmpty) return Padding(padding: const EdgeInsets.all(20),
      child: Center(child: Text('候选池为空，搜索落雪歌曲后自动归池', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))));
    return Column(children: widget.recordings.take(20).map((r) {
      final expanded = _open.contains(r.recordingId);
      final List<CandidateEntry> cands = expanded ? widget.candidatesFor(r.recordingId) : const <CandidateEntry>[];
      return Card(
        child: Column(children: [
          ListTile(
            leading: CircleAvatar(child: Text('♪', style: TextStyle(color: cs.primary))),
            title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            subtitle: Text(r.artist + ' · ' + r.copies.toString() + ' 候选', style: const TextStyle(fontSize: 10)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(8)),
                child: Text(r.copies.toString() + ' 候选', style: TextStyle(fontSize: 9, color: cs.onPrimaryContainer, fontWeight: FontWeight.bold))),
              Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18),
            ]),
            onTap: () => setState(() { expanded ? _open.remove(r.recordingId) : _open.add(r.recordingId); }),
          ),
          if (expanded) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(children: cands.asMap().entries.map((ce) {
              final idx = ce.key; final c = ce.value;
              final tag = c.song.sourceTag ?? '酷狗';
              final sc = c.score;
              final scColor = sc >= 80 ? Colors.teal.shade700 : sc >= 60 ? Colors.amber.shade700 : cs.error;
              return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
                Container(width: 20, height: 20, decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(6)),
                  child: Center(child: Text((idx + 1).toString(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: cs.onPrimaryContainer)))),
                const SizedBox(width: 8),
                Expanded(child: Text(tag + (idx == 0 ? ' · 播放源' : ''), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))),
                SizedBox(width: 60, child: LinearProgressIndicator(value: sc / 100, color: scColor, backgroundColor: cs.surfaceContainerHighest, minHeight: 4)),
                const SizedBox(width: 6),
                SizedBox(width: 30, child: Text(sc.toString(), textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: scColor))),
              ]));
            }).toList())),
        ]),
      );
    }).toList());
  }
}
