// [Luolin] 本地混合歌单 UI（T-093 / PRD F-002）—— 让"我的歌单"真正能用
// 独立页，从落雪音源页入口进入；复用 LocalPlaylistRepository + SongListItem + playOnlinePlaylist。
// 不侵入 favorites_page（800+行 God object），铁律 10 可逆。

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models/playlist.dart';
import '../../data/models/song.dart';
import '../../data/repositories/local_playlist_repository.dart';
import '../../providers/player_provider.dart';
import '../../widgets/song_list_item.dart';
import '../../core/utils/app_text_context_menu.dart';

class LocalPlaylistPage extends StatefulWidget {
  const LocalPlaylistPage({super.key});
  @override
  State<LocalPlaylistPage> createState() => _LocalPlaylistPageState();
}

class _LocalPlaylistPageState extends State<LocalPlaylistPage> {
  final _repo = LocalPlaylistRepository.instance;
  List<Playlist> _lists = const <Playlist>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final lists = await _repo.loadAll();
    if (mounted)
      setState(() {
        _lists = lists;
        _loading = false;
      });
  }

  Future<void> _create() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建混合歌单'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          // 统一右键/长按菜单（项目规则：每个 TextField 都要接）
          contextMenuBuilder: buildAppTextContextMenu,
          decoration: const InputDecoration(
            hintText: '歌单名',
            labelText: '可混合酷狗与落雪歌曲',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _repo.create(name);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('本地混合歌单'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '新建',
            onPressed: _create,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _lists.isEmpty
          ? const Center(child: Text('还没有混合歌单。点右上 + 新建，可同时装酷狗与落雪歌曲。'))
          : ListView.builder(
              itemCount: _lists.length,
              itemBuilder: (context, i) {
                final p = _lists[i];
                final linCount = p.songs
                    .where((s) => s.sourceTag != null)
                    .length;
                return ListTile(
                  leading: const Icon(Icons.library_music_outlined),
                  title: Text(p.name),
                  subtitle: Text('${p.songs.length} 首 · 落雪 $linCount 首'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _LocalPlaylistDetail(
                        listId: p.id,
                        repo: _repo,
                        onChanged: _load,
                      ),
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: '删除歌单',
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('删除「${p.name}」？'),
                          content: const Text('只删除歌单与成员，不删除本地歌曲文件。'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('取消'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('删除'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await _repo.delete(p.id);
                        _load();
                      }
                    },
                  ),
                );
              },
            ),
    );
  }
}

class _LocalPlaylistDetail extends StatefulWidget {
  final String listId;
  final LocalPlaylistRepository repo;
  final VoidCallback onChanged;
  const _LocalPlaylistDetail({
    required this.listId,
    required this.repo,
    required this.onChanged,
  });
  @override
  State<_LocalPlaylistDetail> createState() => _LocalPlaylistDetailState();
}

class _LocalPlaylistDetailState extends State<_LocalPlaylistDetail> {
  Playlist? _playlist;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.repo.loadAll();
    final p = all
        .where((e) => e.id == widget.listId)
        .cast<Playlist?>()
        .firstOrNull;
    if (mounted)
      setState(() {
        _playlist = p;
      });
  }

  /// 加当前播放队列里的歌（酷狗+落雪条目都带上），方便快速验证混合成员。
  Future<void> _addFromQueue() async {
    final p = _playlist;
    if (p == null) return;
    final songs = List<Song>.from(context.read<PlayerProvider>().playlist);
    if (songs.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('播放队列为空')));
      return;
    }
    for (final s in songs) await widget.repo.addSong(p.id, s);
    await _load();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final p = _playlist;
    return Scaffold(
      appBar: AppBar(
        title: Text(p?.name ?? '歌单'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '从播放队列添加',
            onPressed: _addFromQueue,
          ),
        ],
      ),
      body: p == null
          ? const Center(child: Text('歌单不存在'))
          : p.songs.isEmpty
          ? const Center(child: Text('空歌单。点右上 + 把当前播放队列的歌加进来。'))
          : ListView.builder(
              itemCount: p.songs.length,
              itemBuilder: (context, i) {
                final s = p.songs[i];
                return SongListItem(
                  song: s,
                  showDuration: false,
                  onTap: () => context
                      .read<PlayerProvider>()
                      .playOnlinePlaylist(p.songs, i),
                  trailingActions: SongTrailingActions.detailAndMv,
                );
              },
            ),
    );
  }
}
