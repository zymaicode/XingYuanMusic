import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/layout/page_layout.dart';
import '../../core/services/xy_event.dart';
import '../../core/theme/app_dimens.dart';
import '../../services/musicdl/musicdl_bridge.dart';
import '../../services/xy_governance/xy_source_labels.dart';
import '../../widgets/lin_source_visualization.dart';

/// 云渡音源二级页面：按落雪源页的产品结构展示健康度、源池与治理入口。
///
/// B 路端侧源支持总开关、逐源启停、排序与一键检测；C 路云端源由服务端
/// 托管，页面展示服务端返回的源清单和本进程补位统计。
class YunduSourcePage extends StatefulWidget {
  const YunduSourcePage({super.key});

  @override
  State<YunduSourcePage> createState() => _YunduSourcePageState();
}

class _YunduSourcePageState extends State<YunduSourcePage> {
  bool _loading = true;
  bool _probingAll = false;
  String _probePhase = '';
  List<String> _sources = const <String>[];
  Map<String, bool> _probeResults = <String, bool>{};
  late final ValueNotifier<int> _configRevision;

  @override
  void initState() {
    super.initState();
    _configRevision = MusicDlBridge.instance.configRevision;
    _configRevision.addListener(_onConfigChanged);
    unawaited(_load());
  }

  void _onConfigChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _configRevision.removeListener(_onConfigChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final sw = Stopwatch()..start();
    if (mounted) setState(() => _loading = true);
    final bridge = MusicDlBridge.instance;
    try {
      await bridge.loadPreferences();
    } catch (_) {}
    var sources = const <String>[];
    if (bridge.hasEngine) {
      try {
        sources = await bridge.sources().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _sources = sources;
      _loading = false;
    });
    XyEvent.log('yundu.source.load', {
      'engine': bridge.engineId,
      'hasEngine': bridge.hasEngine,
      'sources': sources.length,
      'managed': bridge.canManageSources,
      'enabled': bridge.userEnabled,
      'ms': sw.elapsedMilliseconds,
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleGlobal(bool value) async {
    await MusicDlBridge.instance.setUserEnabled(value);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _toggleSource(String sourceId, bool value) async {
    await MusicDlBridge.instance.setSourceEnabled(sourceId, value);
    if (!mounted) return;
    setState(() {
      if (!value) _probeResults.remove(sourceId);
    });
  }

  Future<void> _moveSource(String sourceId, int delta) async {
    final bridge = MusicDlBridge.instance;
    final ordered = bridge.orderedSources(_sources);
    final index = ordered.indexOf(sourceId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= ordered.length) return;
    final item = ordered.removeAt(index);
    ordered.insert(target, item);
    await bridge.saveSourceOrder(ordered);
    if (mounted) setState(() {});
  }

  Future<void> _runProbe() async {
    final bridge = MusicDlBridge.instance;
    if (!bridge.canManageSources) {
      XyEvent.log('yundu.probe.skip', {'reason': 'server_managed'});
      _toast('C 路源由服务端托管，刷新即可查看服务端状态');
      return;
    }
    if (!bridge.userEnabled) {
      XyEvent.log('yundu.probe.skip', {'reason': 'disabled'});
      _toast('请先开启云渡音源总开关');
      return;
    }
    final ids = bridge.enabledSources(_sources);
    if (ids.isEmpty) {
      XyEvent.log('yundu.probe.skip', {'reason': 'no_sources'});
      _toast('没有已启用的云渡源可检测');
      return;
    }
    setState(() {
      _probingAll = true;
      _probePhase = '检测中…';
    });
    final probeSw = Stopwatch()..start();
    Map<String, bool> results = <String, bool>{};
    try {
      results = await bridge.probeSources(ids);
    } catch (_) {}
    if (!mounted) return;
    final okCount = results.values.where((value) => value).length;
    setState(() {
      _probingAll = false;
      _probePhase = '';
      _probeResults = results;
    });
    XyEvent.log('yundu.probe', {
      'total': ids.length,
      'ok': okCount,
      'ms': probeSw.elapsedMilliseconds,
    });
    _toast('检测完成：$okCount / ' + ids.length.toString() + ' 个源返回结果');
  }

  Future<void> _openGovernance() async {
    XyEvent.log('yundu.open', {'target': 'governance'});
    await Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamed('/yundu_governance');
    if (mounted) await _load();
  }

  String _engineLabel(String id) {
    switch (id) {
      case 'native_dart':
        return 'B 路 · 端侧 Dart 源';
      case 'remote':
        return 'C 路 · 云端服务端';
      default:
        return '未启用';
    }
  }

  String _fmtTime(DateTime? time) {
    if (time == null) return '暂无';
    String two(int value) => value.toString().padLeft(2, '0');
    return two(time.hour) + ':' + two(time.minute) + ':' + two(time.second);
  }

  String _displayName(String sourceId) {
    final lower = sourceId.toLowerCase();
    if (lower.contains('soda')) return '汽水音乐';
    if (lower.contains('kuwo')) return '酷我音乐';
    if (lower.contains('kugou')) return '酷狗音乐';
    if (lower.contains('qq') || lower.contains('tencent')) return 'QQ 音乐';
    if (lower.contains('netease') || lower.contains('cloudmusic')) {
      return '网易云音乐';
    }
    if (lower.contains('migu')) return '咪咕音乐';
    if (lower.contains('fivesing') || lower.contains('5sing')) return '5sing';
    if (lower.contains('qianqian')) return '千千音乐';
    return sourceId.replaceAll('MusicClient', '').replaceAll('Direct', '');
  }

  String _statsText(MusicDlGovernanceSnapshot snap, String sourceId) {
    final matches = snap.sources.values.where((m) => m.source == sourceId);
    if (matches.isEmpty) return '暂无云渡补位记录 · 等待落雪失败后触发';
    final m = matches.first;
    return '成功 ' +
        m.successes.toString() +
        ' 次 · 平均 ' +
        m.averageMs.toString() +
        ' ms · 最近成功 ' +
        _fmtTime(m.lastSuccessAt);
  }

  String _gradeText(MusicDlGovernanceSnapshot snap) {
    if (snap.attempts == 0) return '● 暂无数据';
    final rate = snap.successRate;
    if (rate >= 0.8) return '● 运行良好';
    if (rate >= 0.6) return '● 基本可用';
    return '● 需关注';
  }

  IconData _platformIcon(String sourceId) {
    final lower = sourceId.toLowerCase();
    if (lower.contains('soda')) return Icons.bubble_chart_outlined;
    if (lower.contains('netease')) return Icons.cloud_outlined;
    if (lower.contains('qq') || lower.contains('tencent')) {
      return Icons.chat_bubble_outline;
    }
    if (lower.contains('kuwo') || lower.contains('kugou')) {
      return Icons.graphic_eq_rounded;
    }
    if (lower.contains('migu')) return Icons.music_note_rounded;
    return Icons.cloud_queue_outlined;
  }

  Widget _buildSourceTile(
    BuildContext context,
    MusicDlBridge bridge,
    MusicDlGovernanceSnapshot snap,
    List<String> ordered,
    int index,
  ) {
    final sourceId = ordered[index];
    final canManage = bridge.canManageSources;
    return _YunduSourceTile(
      sourceId: sourceId,
      displayName: _displayName(sourceId),
      tag: XySourceLabels.yunduSourceTag(sourceId),
      engineLabel: canManage ? '端侧源' : '云端源',
      icon: _platformIcon(sourceId),
      enabled: bridge.isSourceEnabled(sourceId),
      canManage: canManage,
      statsText: _statsText(snap, sourceId),
      probeOk: _probeResults[sourceId],
      canMoveUp: canManage && index > 0,
      canMoveDown: canManage && index < ordered.length - 1,
      onToggle: canManage
          ? (value) => unawaited(_toggleSource(sourceId, value))
          : null,
      onMoveUp: canManage && index > 0
          ? () => unawaited(_moveSource(sourceId, -1))
          : null,
      onMoveDown: canManage && index < ordered.length - 1
          ? () => unawaited(_moveSource(sourceId, 1))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final bridge = MusicDlBridge.instance;
    final snap = bridge.governanceSnapshot;
    final ordered = bridge.orderedSources(_sources);
    final canManage = bridge.canManageSources;
    final total = ordered.length;
    final enabledCount = canManage
        ? ordered.where(bridge.isSourceEnabled).length
        : total;
    final hasData = snap.attempts > 0;
    final score = hasData ? snap.successRate * 100 : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('云渡音源'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: ContentWidth(
        maxWidth: AppLayout.readableMaxWidth,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                children: [
                  LinSectionHeader(
                    title: '云渡源健康度',
                    subtitle: canManage ? '端侧补位源可用性概览' : '云端补位源可用性概览',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_probingAll)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Text(
                              _probePhase,
                              style: TextStyle(fontSize: 11, color: cs.primary),
                            ),
                          ),
                        if (canManage)
                          IconButton(
                            tooltip: '一键检测已启用云渡源',
                            icon: Icon(
                              _probingAll
                                  ? Icons.hourglass_top_rounded
                                  : Icons.radar_rounded,
                              size: 20,
                              color: cs.primary,
                            ),
                            onPressed: _probingAll
                                ? null
                                : () => unawaited(_runProbe()),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: _YunduHealthGauge(
                      score: score,
                      hasData: hasData,
                      grade: _gradeText(snap),
                      enabledCount: enabledCount,
                      totalCount: total,
                      attempts: snap.attempts,
                      successes: snap.successes,
                      failures: snap.failures,
                      averageMs: snap.averageMs,
                      lastSuccess: _fmtTime(snap.lastSuccessAt),
                      lastFailure: _fmtTime(snap.lastFailureAt),
                    ),
                  ),
                  LinSectionHeader(
                    title: '云渡源',
                    subtitle: canManage
                        ? '可启停、排序与检测 · 可用 $total 个'
                        : '由服务端配置管理 · 可用 $total 个',
                  ),
                  SwitchListTile(
                    title: const Text('启用云渡音源'),
                    subtitle: Text(
                      bridge.hasEngine
                          ? '当前引擎：' +
                                _engineLabel(bridge.engineId) +
                                '。搜索时云渡与落雪并列；播放取链仍落雪优先，落雪失败后由云渡补位；关闭后不发起云渡搜索与补位请求。'
                          : '当前构建未启用云渡音源（MUSICDL_ENGINE=disabled）。',
                    ),
                    value: bridge.hasEngine && bridge.userEnabled,
                    onChanged: bridge.hasEngine ? _toggleGlobal : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Text(
                      canManage
                          ? '已启用 ' +
                                enabledCount.toString() +
                                ' / ' +
                                total.toString() +
                                ' 个源 · 停用或排序只影响云渡 B 路补位，不会删除任何数据。'
                          : 'C 路云端源由服务端配置管理；下方展示服务端返回的可用源清单与本进程统计。',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  if (ordered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: Text(
                        bridge.hasEngine
                            ? '当前没有返回可用源'
                            : '当前构建未启用云渡音源（MUSICDL_ENGINE=disabled）',
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    ...List<Widget>.generate(
                      ordered.length,
                      (index) => _buildSourceTile(
                        context,
                        bridge,
                        snap,
                        ordered,
                        index,
                      ),
                    ),
                  LinSectionHeader(title: '云渡治理', subtitle: '请求成功率、平均耗时与源级统计'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Card(
                      child: ListTile(
                        leading: const Icon(Icons.hub_outlined),
                        title: const Text('打开云渡治理'),
                        subtitle: const Text('查看独立于落雪治理层的云渡补位统计与规则'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openGovernance,
                      ),
                    ),
                  ),
                  LinSectionHeader(
                    title: '关于云渡',
                    subtitle: '与落雪并列的搜索源 / 取链补位源',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: SelectableText(
                      '· 云渡与落雪并列展示搜索结果；播放取链时落雪优先，落雪失败后由云渡补位。\n'
                      '· B 路端侧源可在本页启停、排序和一键检测；停用或排序不会删除任何歌单与播放数据。\n'
                      '· C 路远端源由服务端配置管理；本页只读展示服务端返回的可用源与本进程统计。\n'
                      '· 云渡只解析播放地址，不改变歌曲版本；只按实际返回音质展示，试听片段不冒充整曲。\n'
                      '· 云渡治理数据独立于落雪治理层，只统计本进程内云渡补位请求。',
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _YunduHealthGauge extends StatelessWidget {
  const _YunduHealthGauge({
    required this.score,
    required this.hasData,
    required this.grade,
    required this.enabledCount,
    required this.totalCount,
    required this.attempts,
    required this.successes,
    required this.failures,
    required this.averageMs,
    required this.lastSuccess,
    required this.lastFailure,
  });

  final double score;
  final bool hasData;
  final String grade;
  final int enabledCount;
  final int totalCount;
  final int attempts;
  final int successes;
  final int failures;
  final int averageMs;
  final String lastSuccess;
  final String lastFailure;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final color = !hasData
        ? cs.primary
        : score >= 80
        ? Colors.teal.shade700
        : score >= 60
        ? Colors.amber.shade700
        : cs.error;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .55)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 106,
            height: 106,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _YunduGaugePainter(
                      hasData ? score / 100 : 0,
                      color,
                      cs.surfaceContainerHighest,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hasData ? score.round().toString() : '—',
                      style: TextStyle(
                        fontSize: 30,
                        height: 1.0,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '成功率',
                      style: tt.labelSmall?.copyWith(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    grade,
                    style: tt.labelSmall?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '$enabledCount 个源启用 · $totalCount 个源可用',
                  style: tt.titleSmall?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '累计 ' +
                      attempts.toString() +
                      ' 次 · 成功 ' +
                      successes.toString() +
                      ' / 失败 ' +
                      failures.toString(),
                  style: tt.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.3,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '平均耗时 ' + averageMs.toString() + ' ms · 最近成功 ' + lastSuccess,
                  style: tt.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.3,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '最近失败 ' + lastFailure,
                  style: tt.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 1.3,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Icon(
                      Icons.cloud_sync_outlined,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '仅统计落雪失败后的云渡补位',
                      style: tt.labelSmall?.copyWith(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _YunduGaugePainter extends CustomPainter {
  _YunduGaugePainter(this.value, this.color, this.track);

  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const start = 135.0;
    const sweep = 270.0;
    final bg = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect.deflate(6),
      math.pi * start / 180,
      math.pi * sweep / 180,
      false,
      bg,
    );
    if (value > 0) {
      final fg = Paint()
        ..shader = SweepGradient(
          startAngle: math.pi * start / 180,
          colors: [color.withValues(alpha: .55), color],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        rect.deflate(6),
        math.pi * start / 180,
        math.pi * sweep / 180 * value.clamp(0.0, 1.0),
        false,
        fg,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _YunduGaugePainter old) =>
      old.value != value || old.color != color;
}

class _YunduSourceTile extends StatelessWidget {
  const _YunduSourceTile({
    required this.sourceId,
    required this.displayName,
    required this.tag,
    required this.engineLabel,
    required this.icon,
    required this.enabled,
    required this.canManage,
    required this.statsText,
    required this.probeOk,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggle,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final String sourceId;
  final String displayName;
  final String tag;
  final String engineLabel;
  final IconData icon;
  final bool enabled;
  final bool canManage;
  final String statsText;
  final bool? probeOk;
  final bool canMoveUp;
  final bool canMoveDown;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  Widget _badge(ColorScheme cs, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: cs.secondaryContainer,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: cs.onSecondaryContainer,
      ),
    ),
  );

  Widget _action(
    ColorScheme cs,
    IconData icon,
    String tip,
    VoidCallback? onPressed,
  ) {
    return IconButton(
      tooltip: tip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 38, height: 34),
      color: cs.onSurfaceVariant,
      disabledColor: cs.onSurfaceVariant.withValues(alpha: .3),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: cs.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodyLarge?.copyWith(
                              fontSize: 15,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _badge(cs, tag),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sourceId + ' · ' + engineLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.labelSmall?.copyWith(
                        fontSize: 11,
                        color: cs.onSurfaceVariant.withValues(alpha: .85),
                      ),
                    ),
                  ],
                ),
              ),
              if (canManage)
                Switch(
                  value: enabled,
                  onChanged: onToggle,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Tooltip(
                    message: '云端源由服务端托管',
                    child: Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  statsText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(
                    fontSize: 11,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              if (canManage) ...[
                _action(
                  cs,
                  Icons.arrow_upward_rounded,
                  '上移',
                  canMoveUp ? onMoveUp : null,
                ),
                _action(
                  cs,
                  Icons.arrow_downward_rounded,
                  '下移',
                  canMoveDown ? onMoveDown : null,
                ),
              ],
            ],
          ),
          if (probeOk != null) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                Icon(
                  probeOk! ? Icons.check_circle_outline : Icons.error_outline,
                  size: 14,
                  color: probeOk! ? Colors.teal.shade700 : cs.error,
                ),
                const SizedBox(width: 4),
                Text(
                  probeOk! ? '检测返回结果' : '检测未返回结果',
                  style: tt.labelSmall?.copyWith(
                    fontSize: 11,
                    color: probeOk! ? Colors.teal.shade700 : cs.error,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
