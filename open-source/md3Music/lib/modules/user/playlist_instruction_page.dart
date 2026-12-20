import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/playlist.dart';
import '../../data/models/playlist_edit_snapshot.dart';
import '../../data/models/song.dart';
import '../../services/xy_instruction/xy_instruction_models.dart';
import '../../services/xy_instruction/xy_instruction_service.dart';
import '../../services/xy_instruction/xy_instruction_telemetry.dart';

/// 「我的」页 AI 指令入口：把网页 AI 返回的 JSON 指令粘贴进来，
/// 本地 dry-run 预览 diff，确认后一次性写入本地歌单。
class PlaylistInstructionPage extends StatefulWidget {
  final XyPlaylistInstructionService? service;

  const PlaylistInstructionPage({super.key, this.service});

  @override
  State<PlaylistInstructionPage> createState() =>
      _PlaylistInstructionPageState();
}

class _PlaylistInstructionPageState extends State<PlaylistInstructionPage> {
  late final XyPlaylistInstructionService _service =
      widget.service ?? XyPlaylistInstructionService();
  final TextEditingController _controller = TextEditingController();

  XyInstructionPreview? _preview;
  XyInstructionApplyResult? _lastResult;
  bool _busy = false;
  List<Playlist>? _playlists;
  final GlobalKey _previewKey = GlobalKey();
  final GlobalKey _resultKey = GlobalKey();
  final Stopwatch _pageSw = Stopwatch();

  @override
  void initState() {
    super.initState();
    _pageSw.start();
    XyInstructionTelemetry.action('page_open');
    unawaited(_refreshPlaylistSummary(trigger: 'init'));
  }

  @override
  void dispose() {
    XyInstructionTelemetry.action(
      'page_close',
      extra: <String, Object?>{'ms': _pageSw.elapsedMilliseconds},
    );
    _controller.dispose();
    super.dispose();
  }

  Future<void> _refreshPlaylistSummary({String trigger = 'auto'}) async {
    final sw = Stopwatch()..start();
    try {
      final list = await _service.loadVisiblePlaylists();
      if (mounted) setState(() => _playlists = list);
      XyInstructionTelemetry.action(
        'refresh_playlists',
        extra: <String, Object?>{
          'trigger': trigger,
          'ok': true,
          'count': list.length,
          'ms': sw.elapsedMilliseconds,
        },
      );
    } catch (e) {
      XyInstructionTelemetry.action(
        'refresh_playlists',
        extra: <String, Object?>{
          'trigger': trigger,
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'err': XyInstructionTelemetry.errType(e),
        },
      );
    }
  }

  void _scrollTo(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        alignment: 0.05,
      );
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyPrompt({required bool includeContext}) async {
    if (_busy) return;
    final sw = Stopwatch()..start();
    setState(() => _busy = true);
    try {
      final text = await _service.buildPrompt(includeContext: includeContext);
      await Clipboard.setData(ClipboardData(text: text));
      XyInstructionTelemetry.action(
        'copy_prompt',
        extra: <String, Object?>{
          'ctx': includeContext,
          'ok': true,
          'len': text.length,
          'ms': sw.elapsedMilliseconds,
        },
      );
      _toast(includeContext ? '已复制规则和歌单摘要；请在网页 AI 里补充你的整理需求' : '已复制规则文档');
    } catch (e) {
      XyInstructionTelemetry.action(
        'copy_prompt',
        extra: <String, Object?>{
          'ctx': includeContext,
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'err': XyInstructionTelemetry.errType(e),
        },
      );
      _toast('复制失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteFromClipboard() async {
    if (_busy) return;
    try {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text;
      if (text == null || text.trim().isEmpty) {
        XyInstructionTelemetry.action(
          'paste',
          extra: const <String, Object?>{'ok': false, 'reason': 'empty'},
        );
        _toast('剪贴板里没有文本');
        return;
      }
      _controller.text = text;
      XyInstructionTelemetry.action(
        'paste',
        extra: <String, Object?>{'ok': true, 'len': text.length},
      );
      if (mounted) {
        setState(() {
          _preview = null;
          _lastResult = null;
        });
      }
    } catch (e) {
      XyInstructionTelemetry.action(
        'paste',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'error',
          'err': XyInstructionTelemetry.errType(e),
        },
      );
      _toast('读取剪贴板失败');
    }
  }

  Future<void> _generatePreview() async {
    if (_busy) return;
    final sw = Stopwatch()..start();
    final input = _controller.text.trim();
    if (input.isEmpty) {
      XyInstructionTelemetry.action(
        'preview',
        extra: const <String, Object?>{'ok': false, 'reason': 'empty'},
      );
      _toast('请先粘贴网页 AI 返回的 JSON 指令');
      return;
    }
    if (_playlists != null && _playlists!.isEmpty) {
      XyInstructionTelemetry.action(
        'preview',
        extra: const <String, Object?>{'ok': false, 'reason': 'no_playlists'},
      );
      _toast('还没有可用于 AI 指令的普通本地歌单，请先创建或导入歌单');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final preview = await _service.preview(input);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _lastResult = null;
        _busy = false;
      });
      XyInstructionTelemetry.action(
        'preview',
        extra: <String, Object?>{
          'ok': preview.ok,
          'parse_ok': preview.parseResult.ok,
          'changes': preview.plan?.changes.length ?? 0,
          'errs':
              preview.parseResult.issues.length +
              (preview.plan?.errors.length ?? 0),
          'ms': sw.elapsedMilliseconds,
        },
      );
      _scrollTo(_previewKey);
      if (!preview.parseResult.ok) {
        _toast('指令格式未通过校验，请查看预览区的错误提示');
      } else if (preview.plan != null && preview.plan!.errors.isNotEmpty) {
        _toast('指令校验未通过，请查看错误提示');
      } else if (preview.plan != null && !preview.plan!.hasChanges) {
        _toast('预览完成：没有产生任何变更');
      } else {
        _toast('预览已生成，请确认后执行');
      }
    } catch (e) {
      XyInstructionTelemetry.action(
        'preview',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'exception',
          'err': XyInstructionTelemetry.errType(e),
          'ms': sw.elapsedMilliseconds,
        },
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('预览失败：$e');
    }
  }

  Future<void> _applyPlan() async {
    final plan = _preview?.plan;
    if (_busy || plan == null || !plan.canApply) return;
    final sw = Stopwatch()..start();
    setState(() => _busy = true);
    try {
      final result = await _service.apply(plan);
      if (!mounted) return;
      setState(() {
        _lastResult = result;
        _preview = null;
        _busy = false;
      });
      XyInstructionTelemetry.action(
        'apply',
        extra: <String, Object?>{
          'ok': true,
          'changes': result.changes.length,
          'ms': sw.elapsedMilliseconds,
        },
      );
      _scrollTo(_resultKey);
      await _refreshPlaylistSummary(trigger: 'post_apply');
      _toast('已执行 ${result.changes.length} 项歌单变更');
    } on PlaylistEditConflictException catch (e) {
      XyInstructionTelemetry.action(
        'apply',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'conflict',
          'ms': sw.elapsedMilliseconds,
        },
      );
      if (!mounted) return;
      setState(() {
        _preview = null;
        _busy = false;
      });
      _toast(e.message);
    } catch (e) {
      XyInstructionTelemetry.action(
        'apply',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'exception',
          'err': XyInstructionTelemetry.errType(e),
          'ms': sw.elapsedMilliseconds,
        },
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('执行失败：$e');
    }
  }

  Future<void> _undoLast() async {
    final result = _lastResult;
    if (_busy || result == null) return;
    final sw = Stopwatch()..start();
    setState(() => _busy = true);
    try {
      await _service.undo(result);
      if (!mounted) return;
      setState(() {
        _lastResult = null;
        _busy = false;
      });
      XyInstructionTelemetry.action(
        'undo',
        extra: <String, Object?>{
          'ok': true,
          'changes': result.changes.length,
          'ms': sw.elapsedMilliseconds,
        },
      );
      await _refreshPlaylistSummary(trigger: 'post_undo');
      _toast('已撤销本次指令变更');
    } on PlaylistEditConflictException catch (e) {
      XyInstructionTelemetry.action(
        'undo',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'conflict',
          'ms': sw.elapsedMilliseconds,
        },
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(e.message);
    } catch (e) {
      XyInstructionTelemetry.action(
        'undo',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'exception',
          'err': XyInstructionTelemetry.errType(e),
          'ms': sw.elapsedMilliseconds,
        },
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('撤销失败：$e');
    }
  }

  Future<void> _fillExample() async {
    if (_busy) return;
    List<Playlist> playlists;
    try {
      playlists = _playlists ?? await _service.loadVisiblePlaylists();
    } catch (e) {
      XyInstructionTelemetry.action(
        'fill_example',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'load_error',
          'err': XyInstructionTelemetry.errType(e),
        },
      );
      _toast('读取歌单失败，请稍后重试');
      return;
    }
    if (mounted) setState(() => _playlists = playlists);
    if (playlists.length < 2) {
      XyInstructionTelemetry.action(
        'fill_example',
        extra: <String, Object?>{
          'ok': false,
          'reason': 'need_two_playlists',
          'playlists': playlists.length,
        },
      );
      _toast('至少需要两个普通本地歌单才能填入合并示例，请先查看使用说明');
      unawaited(_showGuide());
      return;
    }
    final names = playlists.map((p) => p.name).toSet();
    var target = 'AI 合并示例';
    var i = 2;
    while (names.contains(target)) {
      target = 'AI 合并示例 $i';
      i++;
    }
    final doc = <String, Object?>{
      'version': 1,
      'intent': 'merge_playlists',
      'ops': <Map<String, Object?>>[
        <String, Object?>{
          'op': 'merge',
          'sources': <String>[playlists[0].name, playlists[1].name],
          'target': target,
          'dedupe': true,
        },
      ],
    };
    _controller.text = const JsonEncoder.withIndent('  ').convert(doc);
    if (mounted) {
      setState(() {
        _preview = null;
        _lastResult = null;
      });
    }
    XyInstructionTelemetry.action(
      'fill_example',
      extra: <String, Object?>{'ok': true, 'playlists': playlists.length},
    );
    _toast('已填入合并示例，点击“生成预览”即可体验');
  }

  Future<void> _showPlaylistList() async {
    List<Playlist> playlists;
    try {
      playlists = _playlists ?? await _service.loadVisiblePlaylists();
    } catch (e) {
      XyInstructionTelemetry.action(
        'open_playlists',
        extra: <String, Object?>{
          'ok': false,
          'err': XyInstructionTelemetry.errType(e),
        },
      );
      _toast('读取歌单失败，请稍后重试');
      return;
    }
    XyInstructionTelemetry.action(
      'open_playlists',
      extra: <String, Object?>{'ok': true, 'count': playlists.length},
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('可操作的本地歌单（${playlists.length}）'),
        content: SizedBox(
          width: double.maxFinite,
          child: playlists.isEmpty
              ? const Text('当前没有普通本地歌单。')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final p in playlists)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.queue_music, size: 20),
                        title: Text(p.name),
                        subtitle: Text('${p.songCount} 首'),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _showGuide() async {
    XyInstructionTelemetry.action('open_guide');
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.help_outline, size: 22),
            SizedBox(width: 8),
            Text('AI 指令使用说明'),
          ],
        ),
        content: const SingleChildScrollView(
          child: Text(
            '使用步骤\n'
            '1. 点击“复制规则 + 歌单摘要”。\n'
            '2. 粘贴到 DeepSeek、豆包、通义千问等网页 AI，并在同一条消息里补充你的需求。\n'
            '   示例：把“歌单A”和“歌单B”合并成“合并结果”，去掉重复歌曲。\n'
            '3. 把 AI 返回的 JSON 粘贴到下方输入框。\n'
            '4. 点击“生成预览”，确认变更后点击“确认执行”。\n\n'
            '支持的指令\n'
            '• 新建/删除歌单（create / delete）\n'
            '• 合并歌单（merge）、歌单去重（dedupe）、重命名（rename）、排序（sort）\n'
            '• 反转顺序（reverse）、随机打乱（shuffle）\n'
            '• 追加歌曲（append）、按条件移除歌曲（remove_songs）、筛选创建新歌单（extract）\n'
            '• 筛选条件：标题/歌手/专辑包含或等于、来源标签、时长范围（条件之间按 AND 匹配）\n\n'
            '当前限制\n'
            '• 只作用于当前账号可操作的普通本地歌单；「我喜欢」、其他账号歌单和云端歌单不参与。\n'
            '• 删除歌单、移除歌曲会修改本地数据，但会先展示预览，执行后可撤销。\n'
            '• 首版不支持从网络搜索添加新歌、跨来源同曲自动合并、标签/歌词/音质修改和播放控制。\n'
            '• 去重只按相同曲目 ID 与来源判断，不把不同来源的同名歌曲自动合并。\n'
            '• 单次最多 20 条指令、每个合并/追加操作最多 20 个来源、新歌单最多 50000 首；输入最大 256 KB、JSON 最多 32 层。\n\n'
            'AI 输出不对时\n'
            '• 让网页 AI 只输出一个 JSON 对象，不要输出额外解释。\n'
            '• 代码块、前后说明文字、额外字段、字符串形式的布尔值/版本号已兼容；不支持的 op、缺少必填字段、重复来源或超出上限会报错。\n'
            '• 可以点击“重新复制规则”后让 AI 重写。\n\n'
            '隐私说明\n'
            '• 规则、歌单摘要和预览都在本机处理；App 不会自动把歌单发送到网页 AI。\n'
            '• 只有你主动复制给网页 AI 的内容会离开设备，请自行确认是否包含不想分享的信息。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(_copyPrompt(includeContext: true));
            },
            child: const Text('复制规则 + 歌单摘要'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('AI 指令')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildIntroCard(cs, tt),
              const SizedBox(height: 12),
              _buildPromptActions(cs, tt),
              const SizedBox(height: 12),
              _buildPlaylistSummaryCard(cs, tt),
              const SizedBox(height: 16),
              _buildInputSection(cs, tt),
              if (_preview != null) ...[
                const SizedBox(height: 16),
                _buildPreviewSection(cs, tt),
              ],
              if (_lastResult != null) ...[
                const SizedBox(height: 16),
                _buildResultSection(cs, tt),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIntroCard(ColorScheme cs, TextTheme tt) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, color: cs.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '网页 AI 歌单指令',
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                onPressed: _showGuide,
                icon: const Icon(Icons.help_outline, size: 18),
                label: const Text('使用说明'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '把网页 AI 当作歌单整理助手，按下面 3 步操作即可：',
            style: tt.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          _buildStep(
            cs,
            tt,
            '1',
            '复制规则和歌单摘要',
            '点击下方按钮，复制给 DeepSeek / 豆包 / 通义千问等网页 AI。',
          ),
          _buildStep(
            cs,
            tt,
            '2',
            '在网页 AI 里补充你的需求',
            '例如：把“歌单A”和“歌单B”合并成“合并结果”，去掉重复歌曲。',
          ),
          _buildStep(
            cs,
            tt,
            '3',
            '粘贴 AI 返回的 JSON 并生成预览',
            '确认预览无误后再执行；这里不会自动修改任何歌单。',
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistSummaryCard(ColorScheme cs, TextTheme tt) {
    final playlists = _playlists;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.queue_music, color: cs.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '可操作的本地歌单',
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (playlists != null && playlists.isNotEmpty)
                TextButton(
                  onPressed: _showPlaylistList,
                  child: const Text('查看全部'),
                ),
              IconButton(
                tooltip: '刷新歌单',
                onPressed: _busy
                    ? null
                    : () => _refreshPlaylistSummary(trigger: 'manual'),
                icon: const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
          if (playlists == null)
            Text(
              '正在读取本地歌单…',
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            )
          else if (playlists.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.errorContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '还没有可用于 AI 指令的普通本地歌单。请先在「我的」里新建或导入歌单；'
                '「我喜欢」、其他账号歌单和云端歌单不参与指令。',
                style: tt.bodySmall?.copyWith(
                  color: cs.onErrorContainer,
                  height: 1.4,
                ),
              ),
            )
          else ...[
            Text(
              '当前可操作的本地歌单：${playlists.length} 个',
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in playlists.take(8))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${p.name} · ${p.songCount} 首',
                      style: tt.labelSmall?.copyWith(color: cs.onSurface),
                    ),
                  ),
                if (playlists.length > 8)
                  Text(
                    '… 其余 ${playlists.length - 8} 个见复制的歌单摘要',
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep(
    ColorScheme cs,
    TextTheme tt,
    String n,
    String title,
    String detail,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              n,
              style: tt.labelSmall?.copyWith(
                color: cs.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  detail,
                  style: tt.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPromptActions(ColorScheme cs, TextTheme tt) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : () => _copyPrompt(includeContext: true),
          icon: const Icon(Icons.copy_all, size: 18),
          label: const Text('复制规则 + 歌单摘要'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _copyPrompt(includeContext: false),
          icon: const Icon(Icons.description_outlined, size: 18),
          label: const Text('仅复制规则'),
        ),
      ],
    );
  }

  Widget _buildInputSection(ColorScheme cs, TextTheme tt) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '3. 粘贴 AI 返回的 JSON',
          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          '把网页 AI 的回复整段粘贴进来即可；代码块、前后说明和多余字段会自动处理。',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _controller,
          minLines: 8,
          maxLines: 16,
          enabled: !_busy,
          style: tt.bodySmall?.copyWith(fontFamily: 'monospace'),
          onChanged: (_) {
            if (_preview != null) setState(() => _preview = null);
          },
          decoration: InputDecoration(
            hintText: '''{
  "version": 1,
  "intent": "merge_playlists",
  "ops": [...]
}''',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            filled: true,
            fillColor: cs.surfaceContainerLow,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _pasteFromClipboard,
              icon: const Icon(Icons.content_paste, size: 18),
              label: const Text('粘贴'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _fillExample,
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: const Text('填入示例'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () {
                      XyInstructionTelemetry.action('clear_input');
                      setState(() {
                        _controller.clear();
                        _preview = null;
                        _lastResult = null;
                      });
                    },
              child: const Text('清空'),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _generatePreview,
              icon: const Icon(Icons.preview_outlined, size: 18),
              label: Text(_busy ? '处理中…' : '生成预览'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewSection(ColorScheme cs, TextTheme tt) {
    final preview = _preview!;
    final children = <Widget>[];
    if (!preview.parseResult.ok) {
      children.add(_buildIssueList(cs, tt, preview.parseResult.issues));
      children.add(_buildErrorHint(cs, tt));
    } else if (preview.plan == null) {
      children.add(Text('没有可用的预览结果', style: tt.bodyMedium));
    } else {
      final plan = preview.plan!;
      if (plan.errors.isNotEmpty) {
        children.add(_buildIssueList(cs, tt, plan.errors));
        children.add(_buildErrorHint(cs, tt));
      } else if (!plan.hasChanges) {
        children.add(
          Text(
            '预览完成：没有产生任何变更。',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        );
      } else {
        children.add(
          Text(
            '4. 确认变更预览',
            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        );
        if (plan.warnings.isNotEmpty) {
          children.add(const SizedBox(height: 6));
          for (final w in plan.warnings) {
            children.add(Text('提示：$w', style: tt.bodySmall));
          }
        }
        for (final diff in plan.changes) {
          children.add(const SizedBox(height: 8));
          children.add(_buildDiffCard(cs, tt, diff));
        }
        children.add(const SizedBox(height: 12));
        children.add(
          FilledButton.icon(
            onPressed: _busy ? null : _applyPlan,
            icon: const Icon(Icons.check, size: 18),
            label: Text('确认执行（${plan.changes.length} 项变更）'),
          ),
        );
      }
    }
    return Container(
      key: _previewKey,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildErrorHint(ColorScheme cs, TextTheme tt) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '常见原因：AI 输出不是纯 JSON、歌单名与摘要不一致，或使用了暂不支持的 op。'
            '可以重新复制规则，让 AI 只输出一个 JSON 对象。',
            style: tt.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _copyPrompt(includeContext: true),
            icon: const Icon(Icons.copy_all, size: 18),
            label: const Text('重新复制规则 + 歌单摘要'),
          ),
        ],
      ),
    );
  }

  Widget _buildIssueList(
    ColorScheme cs,
    TextTheme tt,
    List<XyInstructionIssue> issues,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.error_outline, color: cs.error, size: 20),
            const SizedBox(width: 6),
            Text(
              '指令有 ${issues.length} 个问题',
              style: tt.titleSmall?.copyWith(
                color: cs.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final issue in issues)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '• ${issue.display}',
              style: tt.bodySmall?.copyWith(color: cs.error),
            ),
          ),
      ],
    );
  }

  Widget _buildDiffCard(ColorScheme cs, TextTheme tt, XyPlaylistDiff diff) {
    final isCreate = diff.kind == XyDiffKind.create;
    final isRename = diff.kind == XyDiffKind.rename;
    final isDelete = diff.kind == XyDiffKind.delete;
    final icon = isCreate
        ? Icons.add_circle_outline
        : isDelete
        ? Icons.delete_outline
        : isRename
        ? Icons.drive_file_rename_outline
        : Icons.edit_outlined;
    final title = isRename
        ? '${diff.before!.name} → ${diff.after.name}'
        : diff.after.name;
    final summary = isCreate
        ? '新建歌单 · ${diff.afterCount} 首'
        : isDelete
        ? '删除歌单 · 移除 ${diff.beforeCount} 首'
        : isRename
        ? '重命名 · 曲目未改动（${diff.afterCount} 首）'
        : '修改歌单 · ${diff.beforeCount} → ${diff.afterCount} 首';
    final details = <String>[];
    if (diff.addedSongs.isNotEmpty) {
      final samples = diff.addedSongs.take(5).map(_songLabel).join('、');
      details.add(
        '新增 ${diff.addedSongs.length} 首：$samples'
        '${diff.addedSongs.length > 5 ? ' 等' : ''}',
      );
    }
    if (diff.removedSongs.isNotEmpty) {
      final samples = diff.removedSongs.take(5).map(_songLabel).join('、');
      details.add(
        '移除 ${diff.removedSongs.length} 首：$samples'
        '${diff.removedSongs.length > 5 ? ' 等' : ''}',
      );
    }
    if (diff.reordered) details.add('仅调整曲目顺序');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          for (final line in details) ...[
            const SizedBox(height: 3),
            Text(line, style: tt.bodySmall),
          ],
        ],
      ),
    );
  }

  Widget _buildResultSection(ColorScheme cs, TextTheme tt) {
    final result = _lastResult!;
    return Container(
      key: _resultKey,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_outline, color: cs.primary, size: 20),
              const SizedBox(width: 8),
              Text(
                '已执行 ${result.changes.length} 项变更',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final change in result.changes)
            Text('• ${change.playlistName}', style: tt.bodySmall),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _undoLast,
            icon: const Icon(Icons.undo, size: 18),
            label: const Text('撤销本次变更'),
          ),
        ],
      ),
    );
  }

  String _songLabel(Song song) {
    final artist = song.artist.trim();
    return artist.isEmpty ? song.title : '${song.title} - $artist';
  }
}
