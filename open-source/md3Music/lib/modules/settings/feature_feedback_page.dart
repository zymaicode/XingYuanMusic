import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/xy_feedback/xy_feedback_service.dart';

/// 功能反馈 / 功能改进建议提交页。
///
/// 提交时默认附带：账户尾号（取当前账号末 4 位，游客为 guest）、
/// Android 标识（取不到时回退安装标识）、反馈编号，以及应用版本/机型/系统。
/// 用户可关闭识别信息，改为匿名提交。
class FeatureFeedbackPage extends StatefulWidget {
  final XyFeedbackService? service;

  const FeatureFeedbackPage({super.key, this.service});

  @override
  State<FeatureFeedbackPage> createState() => _FeatureFeedbackPageState();
}

class _FeatureFeedbackPageState extends State<FeatureFeedbackPage> {
  late final XyFeedbackService _service =
      widget.service ?? XyFeedbackService.instance;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();
  final TextEditingController _contactController = TextEditingController();

  XyFeedbackType _type = XyFeedbackType.featureFeedback;
  XyFeedbackIdentity? _identity;
  XyFeedbackSubmitResult? _result;
  bool _includeIdentity = true;
  bool _loadingIdentity = true;
  bool _submitting = false;
  String? _error;
  int _identitySeq = 0;

  @override
  void initState() {
    super.initState();
    _loadIdentity();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _loadIdentity() async {
    final seq = ++_identitySeq;
    if (mounted) setState(() => _loadingIdentity = true);
    try {
      final identity = await _service.buildIdentity(
        includeIdentity: _includeIdentity,
      );
      if (!mounted || seq != _identitySeq) return;
      setState(() {
        _identity = identity;
        _loadingIdentity = false;
      });
    } catch (_) {
      if (!mounted || seq != _identitySeq) return;
      setState(() {
        _identity = null;
        _loadingIdentity = false;
      });
    }
  }

  Future<void> _setIncludeIdentity(bool value) async {
    if (_submitting || value == _includeIdentity) return;
    setState(() => _includeIdentity = value);
    await _loadIdentity();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final content = _contentController.text.trim();
    final title = _titleController.text.trim();
    final contact = _contactController.text.trim();
    if (content.length < 5) {
      setState(() => _error = '反馈内容至少需要 5 个字');
      return;
    }
    if (content.length > 2000) {
      setState(() => _error = '反馈内容最多 2000 个字');
      return;
    }
    if (title.length > 80) {
      setState(() => _error = '标题最多 80 个字');
      return;
    }
    if (contact.length > 120) {
      setState(() => _error = '联系方式最多 120 个字');
      return;
    }
    var identity = _identity;
    if (identity == null) {
      await _loadIdentity();
      identity = _identity;
    }
    if (identity == null) {
      setState(() => _error = '识别信息尚未准备好，请稍后重试');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _result = null;
    });
    try {
      final result = await _service.submit(
        type: _type,
        title: title,
        content: content,
        contact: contact,
        identity: identity,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _submitting = false;
        _titleController.clear();
        _contentController.clear();
        _contactController.clear();
      });
      _toast('反馈已提交');
      await _loadIdentity();
    } on XyFeedbackException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '提交失败，请稍后重试';
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast('已复制$label');
  }

  String _deviceLabel(XyFeedbackIdentity identity) {
    if (!identity.includeIdentity) return '不附带';
    if (identity.androidId.isNotEmpty) return identity.androidId;
    if (identity.installId.isNotEmpty) return '安装标识 ${identity.installId}';
    return '未获取';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final identity = _identity;
    return Scaffold(
      appBar: AppBar(title: const Text('功能反馈与改进建议')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Text(
              '遇到功能问题，或希望我们改进什么？提交后会生成反馈编号，便于后续定位和沟通。',
              style: tt.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            SegmentedButton<XyFeedbackType>(
              segments: const [
                ButtonSegment<XyFeedbackType>(
                  value: XyFeedbackType.featureFeedback,
                  label: Text('功能反馈'),
                  icon: Icon(Icons.bug_report_outlined),
                ),
                ButtonSegment<XyFeedbackType>(
                  value: XyFeedbackType.improvementSuggestion,
                  label: Text('改进建议'),
                  icon: Icon(Icons.lightbulb_outline),
                ),
              ],
              selected: <XyFeedbackType>{_type},
              onSelectionChanged: _submitting
                  ? null
                  : (selection) {
                      if (selection.isNotEmpty) {
                        setState(() => _type = selection.first);
                      }
                    },
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey<String>('feedback-title'),
              controller: _titleController,
              enabled: !_submitting,
              maxLength: 80,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '标题（可选）',
                hintText: '一句话概括问题或建议',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey<String>('feedback-content'),
              controller: _contentController,
              enabled: !_submitting,
              minLines: 6,
              maxLines: 12,
              maxLength: 2000,
              textInputAction: TextInputAction.newline,
              decoration: const InputDecoration(
                labelText: '详细描述',
                hintText: '功能反馈：发生了什么、在哪个页面、如何复现。\n改进建议：希望增加或改进什么、使用场景是什么。',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            TextField(
              key: const ValueKey<String>('feedback-contact'),
              controller: _contactController,
              enabled: !_submitting,
              maxLength: 120,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '联系方式（可选）',
                hintText: '邮箱 / QQ / 其他联系方式，仅用于回复本次反馈',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            _buildIdentityCard(cs, tt, identity),
            if (_result != null) ...[
              const SizedBox(height: 12),
              _buildResultCard(cs, tt, _result!),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: tt.bodySmall?.copyWith(color: cs.error)),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey<String>('feedback-submit'),
              onPressed: _submitting || _loadingIdentity ? null : _submit,
              icon: _submitting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined),
              label: Text(_submitting ? '提交中…' : '提交反馈'),
            ),
            const SizedBox(height: 10),
            Text(
              '提交内容会发送到星缘音乐反馈服务器。请勿填写密码、验证码等敏感信息；'
              '反馈内容可能包含你主动填写的联系方式，我们会仅用于回复本次反馈。',
              style: tt.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIdentityCard(
    ColorScheme cs,
    TextTheme tt,
    XyFeedbackIdentity? identity,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.badge_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '反馈识别信息',
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              key: const ValueKey<String>('feedback-include-identity'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('附带账户尾号与设备标识'),
              subtitle: const Text('用于关联反馈和定位设备问题；关闭后匿名提交'),
              value: _includeIdentity,
              onChanged: _submitting ? null : _setIncludeIdentity,
            ),
          ),
          if (_loadingIdentity)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text('正在准备识别信息…', style: tt.bodySmall),
                ],
              ),
            )
          else if (identity != null) ...[
            _identityRow(tt, '反馈编号', identity.feedbackNo),
            _identityRow(tt, '账户尾号', identity.accountLabel),
            _identityRow(tt, 'Android 标识', _deviceLabel(identity)),
            _identityRow(tt, '账户识别码', identity.identifier),
            const SizedBox(height: 4),
            Text(
              '识别码由账户尾号 + Android 标识（或安装标识）+ 反馈编号组成。'
              '应用版本、机型和系统版本会随反馈一并附带，用于定位问题。',
              style: tt.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '识别信息获取失败；可以重试或关闭附带识别信息后匿名提交。',
                style: tt.bodySmall?.copyWith(color: cs.error),
              ),
            ),
          if (identity == null && !_loadingIdentity)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _submitting ? null : _loadIdentity,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试获取识别信息'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _identityRow(TextTheme tt, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: tt.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: tt.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultCard(
    ColorScheme cs,
    TextTheme tt,
    XyFeedbackSubmitResult result,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_outline, color: cs.primary, size: 20),
              const SizedBox(width: 6),
              Text(
                result.duplicate ? '反馈已存在，已复用原编号' : '反馈已提交',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            '反馈编号：${result.ticketNo}',
            style: tt.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          SelectableText(
            '账户识别码：${result.identifier}',
            style: tt.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copy(result.ticketNo, '反馈编号'),
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('复制反馈编号'),
              ),
              OutlinedButton.icon(
                onPressed: () => _copy(result.identifier, '账户识别码'),
                icon: const Icon(Icons.badge_outlined, size: 16),
                label: const Text('复制识别码'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
