// [Luolin] 本地混合歌单仓储（T-013 / PRD §4.3 成员级真值分流）
//
// 单一容器：歌单内可同时有酷狗成员(sourceTag=null/kugou)与落雪成员(sourceTag=lin:*)。
// 成员级真值分流：酷狗成员的增删排序真值在酷狗云（本仓储只缓存快照，不写云）；
// 落雪成员永不写云、本地为真值。写云端由后续 outbox(T-015)负责，本仓储只管本地。
//
// 存储：SharedPreferences 存完整 Playlist JSON（含 songs 快照）——落雪成员必须存完整
// Song（含 linMusicInfo），源失效时仍能展示并按原属源取链。
// 铁律 10（可逆）：独立仓储，删除即回到原状，不改宿主歌单逻辑。

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/playlist.dart';
import '../models/song.dart';

class LocalPlaylistRepository {
  LocalPlaylistRepository._();
  static final LocalPlaylistRepository instance = LocalPlaylistRepository._();

  static const _key = 'luolin_local_playlists';
  static const _schemaVersion = 1;
  static const _keySchema = 'luolin_local_playlists_schema';

  List<Playlist>? _cache;

  Future<void> _ensureSchema() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getInt(_keySchema) ?? 0;
    // 单向升级：只认 <= 当前版本；高版本拒绝读（防数据损坏，对齐 TRD §30.2）。
    if (v > _schemaVersion) {
      throw StateError('本地歌单 schema 版本($v)高于应用支持($_schemaVersion)，请升级应用');
    }
    if (v < _schemaVersion) await prefs.setInt(_keySchema, _schemaVersion);
  }

  // ===== [Luolin] T-037 数据归属 =====

  /// 当前账号解析器，由宿主在登录态变化时注入（默认游客）。
  static String Function() accountResolver = () => Playlist.guestAccount;

  static String get currentAccount => accountResolver();

  /// 是否显示其他账号的歌单（只读）。默认关闭，对应 TRD §18.2-2。
  static bool showOtherAccounts = false;


  /// 可见性：设备资产（guest）永远可见；账号资产仅当前账号可见。

  static bool _visible(Playlist p) {
    if (showOtherAccounts) return true;
    if (p.ownerAccount == Playlist.guestAccount) return true;
    return p.ownerAccount == currentAccount;
  }

  /// 完整列表（不做账号过滤）。内部增删改必须用它，否则会把「其他账号的歌单」写丢。
  Future<List<Playlist>> _fullList() async {
    if (_cache != null) return List.unmodifiable(_cache!);
    await _ensureSchema();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? const <String>[];
    final list = <Playlist>[];
    for (final s in raw) {
      try { list.add(Playlist.fromJson(jsonDecode(s) as Map<String, dynamic>)); } catch (_) {}
    }
    list.sort((a, b) => a.sort.compareTo(b.sort));
    _cache = list;
    return List.unmodifiable(list);
  }
  /// 面向 UI 的列表：按账号可见性过滤（设备资产恒可见）。
  Future<List<Playlist>> loadAll() async {
    final all = await _fullList();
    return List.unmodifiable(all.where(_visible).toList());
  }

  /// 显式包含其他账号的歌单（设置项开启时用）。
  Future<List<Playlist>> loadAllIncludingOthers() => _fullList();

  // ===== [XY] v0.1.16 游客歌单认领 =====

  /// 登录成功后，把「游客资产」整体并入当前账号。
  ///
  /// ## 为什么是自动认领，而不是弹窗问
  ///
  /// 未登录用户极少（主页有登录引导），而游客期的歌单都是**这台设备上自己建的**，
  /// 归属本来就该是「第一个在本机登录的人」。弹窗反而多一步打扰。
  ///
  /// ## 幂等性
  ///
  /// 认领后 `ownerAccount` 变成 `kg:<uid>`，下次再调用时已经找不到 guest 资产 →
  /// 返回 0，不会把别的账号的歌单再认领一遍。
  ///
  /// ## 可逆性（铁律 10）
  ///
  /// 只改 `ownerAccount` 字段，歌单内容与成员一字不动；若判断认领错了，
  /// 把字段改回 `Playlist.guestAccount` 即可恢复。
  Future<int> claimGuestPlaylists() async {
    final account = currentAccount;
    if (account == Playlist.guestAccount) return 0;
    final list = await _fullList();
    var claimed = 0;
    final updated = <Playlist>[];
    for (final p in list) {
      if (p.ownerAccount == Playlist.guestAccount) {
        claimed++;
        updated.add(p.copyWith(ownerAccount: account));
      } else {
        updated.add(p);
      }
    }
    if (claimed > 0) {
      _cache = updated;
      await _persist();
    }
    return claimed;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = (_cache ?? const <Playlist>[]).map((p) => jsonEncode(p.toJson())).toList();
    await prefs.setStringList(_key, raw);
  }

  /// 新建本地混合歌单。id 用时间戳保证唯一。
  Future<Playlist> create(String name, {String? description}) async {
    final list = await _fullList();
    final p = Playlist(
      id: 'local:${DateTime.now().microsecondsSinceEpoch}',
      name: name, description: description, songCount: 0,
      songs: const <Song>[], isLocal: true,
      sort: list.length,
      ownerAccount: currentAccount,
    );
    _cache = [...list, p];
    await _persist();
    return p;
  }

  Future<void> rename(String id, String newName) async {
    final list = await _fullList();
    _cache = list.map((p) => p.id == id ? p.copyWith(name: newName) : p).toList();
    await _persist();
  }

  Future<void> delete(String id) async {
    final list = await _fullList();
    _cache = list.where((p) => p.id != id).toList();
    await _persist();
    // 注意：只删歌单与成员，不删本地歌曲文件（PRD F-003 默认不勾同时删文件）。
  }

  /// 加成员。酷狗成员(sourceTag=null)与落雪成员(sourceTag=lin:*)都存在本地快照；
  /// 写酷狗云端的操作由 outbox 后续负责，本方法绝不调任何云写接口（R-1）。
  Future<void> addSong(String playlistId, Song song) async {
    final list = await _fullList();
    _cache = list.map((p) {
      if (p.id != playlistId) return p;
      // 去重：同 id + 同 sourceTag 视为同一成员（同曲两源可各存一条）。
      if (p.songs.any((s) => s.id == song.id && s.sourceTag == song.sourceTag)) return p;
      final songs = [...p.songs, song];
      return p.copyWith(songs: songs, songCount: songs.length);
    }).toList();
    await _persist();
  }

  Future<void> removeSong(String playlistId, Song song) async {
    final list = await _fullList();
    _cache = list.map((p) {
      if (p.id != playlistId) return p;
      final songs = p.songs.where((s) => !(s.id == song.id && s.sourceTag == song.sourceTag)).toList();
      return p.copyWith(songs: songs, songCount: songs.length);
    }).toList();
    await _persist();
    // 只移除成员，不删本地文件（R-5 / PRD F-003）。
  }

  /// [Luolin] T-037 接管（adopt）：把歌单归属改为当前账号。
  /// 语义（TRD §18.2-6）：酷狗成员保留快照待重匹配，落雪成员保留（设备资产）。
  /// 只改归属，不动成员，可逆（再 adopt 回原账号即可）。
  Future<bool> adopt(String playlistId) async {
    final list = await _fullList();
    if (!list.any((p) => p.id == playlistId)) return false;
    _cache = list
        .map((p) => p.id == playlistId ? p.copyWith(ownerAccount: currentAccount) : p)
        .toList();
    await _persist();
    debugPrint('[LocalPlaylist] adopt $playlistId -> $currentAccount');
    return true;
  }

  /// 灰化标记：源失效只改状态标签，绝不删除成员（R-5）。
  /// 用 Song.copyWith 的 sourceTag 不变，仅靠外部 _linFailedLabels/标记展示；
  /// 本仓储不改 Song 内容，保持成员原样持久化。
  Future<void> reorder(String playlistId, int oldIndex, int newIndex) async {
    final list = await _fullList();
    _cache = list.map((p) {
      if (p.id != playlistId) return p;
      final songs = List<Song>.from(p.songs);
      if (oldIndex < 0 || oldIndex >= songs.length) return p;
      final item = songs.removeAt(oldIndex);
      songs.insert(newIndex.clamp(0, songs.length), item);
      return p.copyWith(songs: songs);
    }).toList();
    await _persist();
  }

  Future<void> clear() async {
    _cache = const <Playlist>[];
    await _persist();
  }

  // ===== [Luolin] T-052 "我喜欢"系统歌单（sys:favorite，混合成员） =====
  // 落雪成员只存本地（R-1：绝不写酷狗云端），酷狗成员仍走云端收藏原生能力。
  static const sysFavoriteId = 'sys:favorite';

  /// 取"我喜欢"里的落雪成员（完整快照）。
  Future<List<Song>> sysFavoriteLinSongs() async {
    final all = await _fullList();
    final fav = all.where((p) => p.id == sysFavoriteId).cast<Playlist?>().firstOrNull;
    return fav?.songs.where((s) => s.sourceTag != null).toList() ?? const <Song>[];
  }

  /// 落雪成员加入"我喜欢"（仅本地）。不存在则自动创建 sys:favorite 歌单。
  Future<void> addSysFavorite(Song song) async {
    if (song.sourceTag == null) return; // 酷狗成员走云端，不进这里
    final all = await _fullList();
    final idx = all.indexWhere((p) => p.id == sysFavoriteId);
    if (idx < 0) {
      final p = Playlist(id: sysFavoriteId, name: '我喜欢', songCount: 1,
        songs: [song], isLocal: true, sort: -1);
      _cache = [...all, p];
    } else {
      final p = all[idx];
      if (p.songs.any((s) => s.id == song.id && s.sourceTag == song.sourceTag)) return;
      final songs = [song, ...p.songs];
      _cache = all.map((e) => e.id == sysFavoriteId
          ? e.copyWith(songs: songs, songCount: songs.length) : e).toList();
    }
    await _persist();
  }

  /// 落雪成员移出"我喜欢"（仅本地，不删歌曲文件 R-5）。
  Future<void> removeSysFavorite(Song song) async {
    final all = await _fullList();
    _cache = all.map((p) {
      if (p.id != sysFavoriteId) return p;
      final songs = p.songs.where((s) => !(s.id == song.id && s.sourceTag == song.sourceTag)).toList();
      return p.copyWith(songs: songs, songCount: songs.length);
    }).toList();
    await _persist();
  }

  void invalidateCache() => _cache = null;
}