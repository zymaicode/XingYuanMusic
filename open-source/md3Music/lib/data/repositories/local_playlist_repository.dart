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

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/xy_event.dart';
import '../models/playlist.dart';
import '../models/playlist_edit_snapshot.dart';
import 'favorites_repository.dart';
import '../models/song.dart';
import '../../services/kugou_api/kugou_api_client.dart';
import '../../services/kugou_api/kugou_models.dart';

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
    final sw = Stopwatch()..start();
    final p = await _create(name, description: description);
    XyEvent.log('playlist.create', {
      'id': p.id,
      'ms': sw.elapsedMilliseconds,
      'total': p.songCount,
    });
    return p;
  }

  Future<Playlist> _create(String name, {String? description}) async {
    final list = await _fullList();
    // [XY] 同一毫秒内批量/脚本连续创建时保证 id 唯一，避免后建歌单覆盖前一张。
    final baseId = 'local:${DateTime.now().microsecondsSinceEpoch}';
    var id = baseId;
    var suffix = 1;
    while (list.any((p) => p.id == id)) {
      id = '$baseId:$suffix';
      suffix++;
    }
    final p = Playlist(
      id: id,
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
    // [XY] v0.1.51：「我喜欢」是**常驻虚拟歌单，禁止重命名**。
    //
    // ## 为什么不只是 UI 藏按钮
    //
    // `asBriefs()` 每次都硬插一条 `name: '我喜欢'` 的条目。若允许改名，
    // 存储里会多出一条「我的最爱」，而列表再插入一条「我喜欢」——
    // 用户会看到**两条收藏歌单**，其中一条是空壳。
    //
    // UI 已经藏了入口，但仓储层必须有断言：同类问题在 v0.1.20 已经因为
    // 「只靠调用方自觉」踩过一次。
    if (id == sysFavoriteId) {
      XyEvent.log('playlist.rename', {'id': id, 'rejected': true});
      return;
    }
    XyEvent.log('playlist.rename', {'id': id});
    final list = await _fullList();
    _cache = list.map((p) => p.id == id ? p.copyWith(name: newName) : p).toList();
    await _persist();
  }

  Future<void> delete(String id) async {
    // [XY] v0.1.51：「我喜欢」**不可删除**（常驻歌单，空也保留）。
    //
    // 当前它不在存储里（虚拟歌单），所以旧代码「恰好删不掉」——
    // 但那是偶然安全：一旦将来改成真实存储（比如要支持离线缓存排序），
    // 这里会立刻变成真删，且用户无感知。显式断言把这个隐患封死。
    if (id == sysFavoriteId) {
      XyEvent.log('playlist.delete', {'id': id, 'rejected': true});
      return;
    }
    XyEvent.log('playlist.delete', {'id': id});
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
    XyEvent.log('playlist.remove', {
      'id': playlistId,
      'song': song.id.length > 8 ? song.id.substring(0, 8) : song.id,
    });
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

  // ===== [XY] v0.1.18 适配层：把本地歌单投影成 UI 认识的形状 =====

  /// 把本地歌单映射成 [KugouPlaylistBrief]。
  ///
  /// ## 为什么要「冒充」成酷狗模型
  ///
  /// UI（我的-收藏页、歌单详情页）是围着 `KugouPlaylistBrief` 写的，
  /// 直接把它改成 `Playlist` 要动 1000+ 行。按铁律 8「差异由适配层承担」，
  /// 这里把本地数据投影成 UI 认识的形状，UI 一行不用改。
  ///
  /// ## 关键约定
  ///
  /// `listId` 填本地 id（形如 `local:<微秒>`）。详情页据此判断走本地还是走云：
  /// 以 `local:` 开头 → 本地；其余 → 老数据（酷狗云，只在导入完成前可能见到）。
  Future<List<KugouPlaylistBrief>> asBriefs() async {
    final all = await loadAll();
    final briefs = all.map(_toBrief).toList();
    // [XY] v0.1.20：「我喜欢」是**虚拟歌单** —— 列表里给个入口，
    // 但歌不在本地歌单库，而是由 `FavoritesRepository`（按账号隔离的收藏键）当唯一真值。
    //
    // 为什么不把红心同时写进本地歌单：那会变成两处存同一批歌，删一边另一边不动，
    // 早晚不一致。这里只借「歌单」这个壳做入口，内容在打开时现取。
    final favorites = await FavoritesRepository().getFavorites();
    briefs.insert(
      0,
      KugouPlaylistBrief(
        id: sysFavoriteId,
        name: '我喜欢',
        songCount: favorites.length,
        listId: sysFavoriteId,
        sort: -1,
      ),
    );
    return List<KugouPlaylistBrief>.unmodifiable(briefs);
  }

  static KugouPlaylistBrief _toBrief(Playlist p) {
    return KugouPlaylistBrief(
      id: p.id,
      name: p.name,
      songCount: p.songCount,
      listId: p.id,
      description: p.description,
      sort: p.sort,
      type: 0,
      source: 0,
      isPri: false,
    );
  }

  /// 按 id 取单个歌单（详情页用）。
  Future<Playlist?> byId(String id) async {
    final all = await _fullList();
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 该 id 是否是本地歌单（详情页据此决定数据源）。
  static bool isLocalId(String id) =>
      id.startsWith('local:') || id == sysFavoriteId;

  // ===== [XY] v0.1.18 从酷狗云端一次性导入 =====

  static String _importKey(String uid) => 'xy_kugou_playlist_import_2_$uid';

  /// 是否已经为 [uid] 做过导入（每账号只导一次）。
  Future<bool> hasImportedFromKugou(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_importKey(uid)) ?? false;
  }

  /// 把酷狗云端的歌单**只读一次**导入本地。
  ///
  /// ## 为什么要导入，而不是「切换后直接用空的本地库」
  ///
  /// 用户现在有真实歌单躺在酷狗云上。如果直接切数据源，他会看到「歌单全没了」——
  /// 那是变相删除用户数据（红线 R-3）。所以要先把云端那批**复制**过来。
  ///
  /// ## 安全边界
  ///
  /// - **只读**：全程只调 `getUserPlaylist` / `getPlaylistSongsByListid`，不写、不删云端；
  /// - **幂等**：导入完写标记，之后不再执行（老用户升级只导一次）；
  /// - **不覆盖**：本地已有同名歌单也照常新建一条（宁可重复，不可丢歌）。
  ///
  /// 返回导入的歌单数；失败返回 -1（调用方保留标记，下次还能重试）。
  Future<int> importFromKugou(String uid, {void Function(String)? onLog}) async {
    if (uid.isEmpty) return 0;
    if (await hasImportedFromKugou(uid)) {
      onLog?.call('[XY] 账号 $uid 的歌单已导入过，跳过');
      return 0;
    }
    final api = KugouApiClient();
    final existing = await _fullList();
    var imported = 0;
    try {
      // 分页拉「我的歌单」：第一页 100 条封顶足够（超出的极罕见）
      final raw = await api.getUserPlaylist(page: 1, pagesize: 100);
      if (raw == null) {
        onLog?.call('[XY] 云端歌单拉取失败，保留未导入状态以便下次重试');
        return -1;
      }
      final data = raw['data'];
      List<dynamic>? list;
      if (data is List) {
        list = data;
      } else if (data is Map<String, dynamic>) {
        list = (data['info'] ?? data['list']) as List<dynamic>?;
      }
      if (list == null) {
        await _markImported(uid);
        return 0;
      }
      final account = 'kg:$uid';
      for (final e in list) {
        if (e is! Map<String, dynamic>) continue;
        // 跳过收藏的专辑（source=2），它们不是用户建的歌单
        final source = (e['source'] as int?) ?? 0;
        if (source == 2) continue;
        final brief = KugouPlaylistBrief.fromJson(e);
        if (brief.listId.isEmpty) continue;
        final songs = await _fetchKugouSongs(api, brief.listId);
        final p = Playlist(
          id: 'local:${DateTime.now().microsecondsSinceEpoch}',
          name: brief.name,
          description: brief.description,
          songCount: songs.length,
          songs: songs,
          isLocal: true,
          sort: existing.length + imported,
          ownerAccount: account,
        );
        _cache = [...(_cache ?? existing), p];
        imported++;
        onLog?.call('[XY] 导入歌单「${brief.name}」${songs.length} 首');
      }
      if (imported > 0) {
        _cache ??= existing;
        await _persist();
      }
      await _markImported(uid);
      onLog?.call('[XY] 云端歌单导入完成，共 $imported 个');
      return imported;
    } catch (e) {
      onLog?.call('[XY] 云端歌单导入失败: $e');
      return -1;
    }
  }

  Future<void> _markImported(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_importKey(uid), true);
  }

  /// 拉一个云端歌单的全部曲目（只读）。
  Future<List<Song>> _fetchKugouSongs(
    KugouApiClient api,
    String listId,
  ) async {
    final out = <Song>[];
    const pageSize = 200;
    for (var page = 1; page <= 25; page++) {
      final r = await api.getPlaylistSongsByListid(
        listid: listId,
        page: page,
        pagesize: pageSize,
      );
      if (r == null || r.songs.isEmpty) break;
      out.addAll(r.songs.map((s) => s.toSong()));
      if (r.songs.length < pageSize) break;
    }
    return out;
  }

  // ===== [XY] AI 指令编辑：快照与原子批量提交 =====

  static bool _editableForInstruction(Playlist p) =>
      p.id != sysFavoriteId &&
      (p.ownerAccount == Playlist.guestAccount ||
          p.ownerAccount == currentAccount);

  static String _instructionFingerprint(List<Playlist> visible) {
    final sorted = List<Playlist>.from(visible)
      ..sort((a, b) => a.id.compareTo(b.id));
    final canonical = sorted.map((p) => p.toJson()).toList(growable: false);
    return sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
  }

  /// 捕获当前账号可编辑的歌单快照；虚拟「我喜欢」不暴露给指令引擎。
  Future<PlaylistEditSnapshot> captureEditSnapshot() async {
    final all = await _fullList();
    final visible = all.where(_editableForInstruction).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return PlaylistEditSnapshot(
      fingerprint: _instructionFingerprint(visible),
      playlists: List<Playlist>.unmodifiable(visible),
      currentAccount: currentAccount,
      protectedIds: const <String>{sysFavoriteId},
    );
  }

  /// 一次性提交指令产生的歌单新增/更新/删除。
  ///
  /// - 写前重新校验可见歌单 fingerprint，冲突则拒绝；
  /// - 保护其他账号、虚拟歌单，避免指令越权修改；
  /// - 单次更新 _cache 与持久化，落盘失败恢复原缓存。
  Future<void> applyEditBatch({
    required String expectedFingerprint,
    required List<Playlist> upserts,
    List<String> deletes = const <String>[],
  }) async {
    final all = await _fullList();
    final visibleBefore = all.where(_editableForInstruction).toList();
    if (_instructionFingerprint(visibleBefore) != expectedFingerprint) {
      throw const PlaylistEditConflictException();
    }
    final seenUpsertIds = <String>{};
    for (final p in upserts) {
      if (p.id.isEmpty) {
        throw const PlaylistEditValidationException('歌单缺少 id');
      }
      if (p.id == sysFavoriteId) {
        throw const PlaylistEditValidationException('不能修改「我喜欢」虚拟歌单');
      }
      if (!seenUpsertIds.add(p.id)) {
        throw const PlaylistEditValidationException('批量提交包含重复歌单 id');
      }
    }
    final deleteSet = deletes.toSet();
    if (deleteSet.contains(sysFavoriteId)) {
      throw const PlaylistEditValidationException('不能删除「我喜欢」虚拟歌单');
    }

    final allById = <String, Playlist>{for (final p in all) p.id: p};
    for (final p in upserts) {
      final old = allById[p.id];
      if (old != null && !_editableForInstruction(old)) {
        throw const PlaylistEditValidationException('不能修改其他账号或受保护歌单');
      }
      if (old == null &&
          !(p.id.startsWith('local:') &&
              (p.ownerAccount == currentAccount ||
                  p.ownerAccount == Playlist.guestAccount))) {
        throw const PlaylistEditValidationException('新歌单必须是当前账号的本地歌单');
      }
    }
    for (final id in deleteSet) {
      final old = allById[id];
      if (old == null) continue;
      if (!_editableForInstruction(old)) {
        throw const PlaylistEditValidationException('不能删除其他账号或受保护歌单');
      }
    }

    final pending = <String, Playlist>{for (final p in upserts) p.id: p};
    final next = <Playlist>[];
    for (final p in all) {
      if (deleteSet.contains(p.id)) continue;
      next.add(pending.remove(p.id) ?? p);
    }
    final appended = pending.values.toList()
      ..sort((a, b) => a.sort.compareTo(b.sort));
    next.addAll(appended);

    final previousCache = _cache;
    _cache = next;
    try {
      await _persist();
    } catch (_) {
      _cache = previousCache;
      rethrow;
    }
  }
}
