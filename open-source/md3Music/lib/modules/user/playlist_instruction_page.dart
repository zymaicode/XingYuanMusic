import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/playlist_edit_snapshot.dart';
import '../../data/models/song.dart';
import '../../services/xy_instruction/xy_instruction_models.dart';
import '../../services/xy_instruction/xy_instruction_service.dart';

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
  int? _playlistCount;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshPlaylistCount());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _refreshPlaylistCount() async {
    try {
      final list = await _service.loadVisiblePlaylists();
      if (mounted) setState(() => _playlistCount = list.length);
    } catch (_) {}
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyPrompt({required bool includeContext}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = await _service.buildPrompt(includeContext: includeContext);
      await Clipboard.setData(ClipboardData(text: text));
      _toast(includeContext ? '已复制规则与歌单摘要' : '已复制规则文档');
    } catch (e) {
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
        _toast('剪贴板里没有文本');
        return;
      }
      _controller.text = text;
      if (mounted) {
        setState(() {
          _preview = null;
          _lastResult = null;
        });
      }
    } catch (_) {
      _toast('读取剪贴板失败');
    }
  }

  Future<void> _generatePreview() async {
    if (_busy) return;
    final input = _controller.text.trim();
    if (input.isEmpty) {
      _toast('请先粘贴网页 AI 返回的 JSON 指令');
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
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('预览失败：$e');
    }
  }

  Future<void> _applyPlan() async {
    final plan = _preview?.plan;
    if (_busy || plan == null || !plan.canApply) return;
    setState(() => _busy = true);
    try {
      final result = await _service.apply(plan);
      if (!mounted) return;
      setState(() {
        _lastResult = result;
        _preview = null;
        _busy = false;
      });
      await _refreshPlaylistCount();
      _toast('已执行 ${result.changes.length} 项歌单变更');
    } on PlaylistEditConflictException catch (e) {
      if (!mounted) return;
      setState(() {
        _preview = null;
        _busy = false;
      });
      _toast(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('执行失败：$e');
    }
  }

  Future<void> _undoLast() async {
    final result = _lastResult;
    if (_busy || result == null) return;
    setState(() => _busy = true);
    try {
      await _service.undo(result);
      if (!mounted) return;
      setState(() {
        _lastResult = null;
        _busy = false;
      });
      await _refreshPlaylistCount();
      _toast('已撤销本次指令变更');
    } on PlaylistEditConflictException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast('撤销失败：$e');
    }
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
              Text(
                '网页 AI 歌单指令',
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '先把规则和歌单摘要复制给网页 AI（DeepSeek / 豆包 / 通义千问等），'
            '再把 AI 返回的 JSON 粘贴到下面。这里只在本地做预览，确认后才会写入本地歌单。',
            style: tt.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          if (_playlistCount != null) ...[
            const SizedBox(height: 6),
            Text(
              '当前可操作的本地歌单：$_playlistCount 个',
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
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
          '1. 粘贴 AI 指令',
          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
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
    } else if (preview.plan == null) {
      children.add(Text('没有可用的预览结果', style: tt.bodyMedium));
    } else {
      final plan = preview.plan!;
      if (plan.errors.isNotEmpty) {
        children.add(_buildIssueList(cs, tt, plan.errors));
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
            '2. 确认变更预览',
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
    final icon = isCreate
        ? Icons.add_circle_outline
        : isRename
        ? Icons.drive_file_rename_outline
        : Icons.edit_outlined;
    final title = isRename
        ? '${diff.before!.name} → ${diff.after.name}'
        : diff.after.name;
    final summary = isCreate
        ? '新建歌单 · ${diff.afterCount} 首'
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
