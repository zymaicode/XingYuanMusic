import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../services/xy_announcement/xy_announcement_actions.dart';
import '../../services/xy_announcement/xy_announcement_models.dart';

String formatXyAnnouncementDate(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

class XyAnnouncementLevelBadge extends StatelessWidget {
  const XyAnnouncementLevelBadge({super.key, required this.level});

  final XyAnnouncementLevel level;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (label, bg, fg) = switch (level) {
      XyAnnouncementLevel.urgent => (
          '紧急',
          colorScheme.errorContainer,
          colorScheme.onErrorContainer,
        ),
      XyAnnouncementLevel.important => (
          '重要',
          colorScheme.tertiaryContainer,
          colorScheme.onTertiaryContainer,
        ),
      XyAnnouncementLevel.normal => (
          '公告',
          colorScheme.secondaryContainer,
          colorScheme.onSecondaryContainer,
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}

void _openImageViewer(BuildContext context, String url, {String? caption}) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.black,
      insetPadding: const EdgeInsets.all(8),
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4,
              child: Center(
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.contain,
                  placeholder: (_, _) => const Center(
                    child: CircularProgressIndicator(),
                  ),
                  errorWidget: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white70,
                    size: 64,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: IconButton(
              tooltip: '关闭',
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ),
          if (caption != null && caption.isNotEmpty)
            Positioned(
              left: 16,
              right: 64,
              bottom: 12,
              child: Text(
                caption,
                style: const TextStyle(color: Colors.white),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Markdown 中的图片渲染（仅允许 https）。
class XyAnnouncementMarkdownImage extends StatelessWidget {
  const XyAnnouncementMarkdownImage({
    super.key,
    required this.uri,
    this.alt,
  });

  final Uri uri;
  final String? alt;

  @override
  Widget build(BuildContext context) {
    if (uri.scheme != 'https') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(alt ?? '[图片]', style: Theme.of(context).textTheme.bodySmall),
      );
    }
    final url = uri.toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: GestureDetector(
        onTap: () => _openImageViewer(context, url, caption: alt),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: CachedNetworkImage(
              imageUrl: url,
              width: double.infinity,
              fit: BoxFit.contain,
              placeholder: (_, _) => const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
              errorWidget: (_, _, _) => SizedBox(
                height: 100,
                child: Center(
                  child: Text(alt ?? '图片加载失败'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Markdown 正文。
class XyAnnouncementMarkdown extends StatelessWidget {
  const XyAnnouncementMarkdown({super.key, required this.markdown});

  final String markdown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14);
    return MarkdownBody(
      data: markdown,
      selectable: true,
      onTapLink: (text, href, title) {
        handleXyAnnouncementLink(context, href);
      },
      styleSheet: MarkdownStyleSheet(
        p: base.copyWith(height: 1.65),
        pPadding: const EdgeInsets.symmetric(vertical: 4),
        a: base.copyWith(
          color: colorScheme.primary,
          decoration: TextDecoration.underline,
        ),
        h1: theme.textTheme.headlineSmall?.copyWith(height: 1.35),
        h1Padding: const EdgeInsets.only(top: 12, bottom: 6),
        h2: theme.textTheme.titleLarge?.copyWith(height: 1.4),
        h2Padding: const EdgeInsets.only(top: 10, bottom: 4),
        h3: theme.textTheme.titleMedium?.copyWith(height: 1.4),
        h3Padding: const EdgeInsets.only(top: 8, bottom: 4),
        strong: const TextStyle(fontWeight: FontWeight.bold),
        em: const TextStyle(fontStyle: FontStyle.italic),
        listBullet: base,
        code: base.copyWith(
          fontFamily: 'monospace',
          backgroundColor: colorScheme.surfaceContainerHighest,
        ),
        codeblockDecoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        codeblockPadding: const EdgeInsets.all(10),
        blockquote: base.copyWith(color: colorScheme.onSurfaceVariant),
        blockquoteDecoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
          border: Border(
            left: BorderSide(color: colorScheme.primary, width: 3),
          ),
        ),
        blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        img: base,
      ),
      sizedImageBuilder: (config) => XyAnnouncementMarkdownImage(
        uri: config.uri,
        alt: config.alt,
      ),
    );
  }
}

/// 公告媒体列表：图片可点开查看，视频进入播放页。
class XyAnnouncementMediaList extends StatelessWidget {
  const XyAnnouncementMediaList({super.key, required this.media});

  final List<XyAnnouncementMedia> media;

  @override
  Widget build(BuildContext context) {
    if (media.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final item in media)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: item.type == 'video'
                ? _VideoCard(item: item)
                : _ImageCard(item: item),
          ),
      ],
    );
  }
}

class _ImageCard extends StatelessWidget {
  const _ImageCard({required this.item});

  final XyAnnouncementMedia item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () => _openImageViewer(context, item.url, caption: item.caption),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: CachedNetworkImage(
                imageUrl: item.url,
                width: double.infinity,
                fit: BoxFit.cover,
                placeholder: (_, _) => const SizedBox(
                  height: 140,
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                ),
                errorWidget: (_, _, _) => SizedBox(
                  height: 120,
                  child: Center(
                    child: Icon(Icons.broken_image_outlined,
                        color: colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
            if (item.caption != null && item.caption!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Text(
                  item.caption!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({required this.item});

  final XyAnnouncementMedia item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final poster = item.poster;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => XyAnnouncementVideoPage(item: item),
            ),
          );
        },
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (poster != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: CachedNetworkImage(
                  imageUrl: poster,
                  width: double.infinity,
                  height: 180,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => const SizedBox(height: 180),
                ),
              )
            else
              Container(
                height: 160,
                color: colorScheme.surfaceContainerHighest,
              ),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow, color: Colors.white, size: 36),
            ),
            if (item.caption != null && item.caption!.isNotEmpty)
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: Text(
                  item.caption!,
                  style: const TextStyle(color: Colors.white),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 公告视频播放页。
class XyAnnouncementVideoPage extends StatefulWidget {
  const XyAnnouncementVideoPage({super.key, required this.item});

  final XyAnnouncementMedia item;

  @override
  State<XyAnnouncementVideoPage> createState() => _XyAnnouncementVideoPageState();
}

class _XyAnnouncementVideoPageState extends State<XyAnnouncementVideoPage> {
  VideoPlayerController? _controller;
  ChewieController? _chewie;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.item.url),
      );
      _controller = controller;
      await controller.initialize();
      if (!mounted) return;
      _chewie = ChewieController(
        videoPlayerController: controller,
        autoPlay: true,
        looping: false,
        aspectRatio: controller.value.aspectRatio > 0
            ? controller.value.aspectRatio
            : 16 / 9,
      );
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.item.caption ?? '公告视频'),
      ),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '视频加载失败',
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: Colors.white70),
                ),
              )
            : _chewie != null
                ? Chewie(controller: _chewie!)
                : const CircularProgressIndicator(),
      ),
    );
  }
}

/// 公告正文/媒体/动作的通用内容区。
class XyAnnouncementContentView extends StatelessWidget {
  const XyAnnouncementContentView({
    super.key,
    required this.announcement,
    this.onAction,
    this.showActions = true,
  });

  final XyAnnouncement announcement;
  final ValueChanged<XyAnnouncementAction>? onAction;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final hasContent = announcement.content.trim().isNotEmpty;
    final hasMedia = announcement.media.isNotEmpty;
    final hasActions = showActions && announcement.actions.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasContent)
          XyAnnouncementMarkdown(markdown: announcement.content),
        if (hasMedia) ...[
          if (hasContent) const SizedBox(height: 12),
          XyAnnouncementMediaList(media: announcement.media),
        ],
        if (hasActions) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final action in announcement.actions)
                FilledButton.tonal(
                  onPressed: () {
                    if (onAction != null) {
                      onAction!(action);
                    } else {
                      handleXyAnnouncementAction(context, action);
                    }
                  },
                  child: Text(action.label),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
