// [Luolin] 治理层本地库（T-095）—— 存活等级持久化
// 独立 db（lin_governance.db），schema 版本化 + 单向升级；高版本数据拒绝读(TRD §30.2)。
// 只存可持久化的治理状态（alive_level）；候选池/健康度可重建，不入库(TRD §6)。
// 铁律 10 可逆：删除本文件+移除状态机挂载即回到内存态。

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory, ConflictAlgorithm;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show Database, OpenDatabaseOptions, databaseFactoryFfi, sqfliteFfiInit;

import '../../services/lin/lin_alive_state_machine.dart';
import '../../services/lin/clock_skew_service.dart'; // [Luolin] T-047 时钟校正
import 'listen_stats_db.dart' show ensureDbFactory;

class LinGovernanceDb {
  LinGovernanceDb._();
  static final LinGovernanceDb instance = LinGovernanceDb._();

  // [Luolin] v3: 加 health_history 表（趋势曲线历史，观测数据可累积）
  static const _schemaVersion = 3;
  Database? _db;
  String? _dbPathOverride; // 测试注入

  Future<String> _defaultPath() async {
    final dir = await getApplicationSupportDirectory();
    return '${dir.path}${Platform.pathSeparator}lin_governance.db';
  }

  Future<Database> _open() async {
    if (_db != null) return _db!;
    if (kIsWeb) throw UnsupportedError('治理层库不支持 Web');
    await ensureDbFactory();
    final path = _dbPathOverride ?? await _defaultPath();
    _db = await databaseFactory.openDatabase(path,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: (db, v) async {
          await db.execute('''
            CREATE TABLE alive_level (
              song_id TEXT PRIMARY KEY,
              level INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE lin_url_cache (
              song_id TEXT PRIMARY KEY,
              url TEXT NOT NULL,
              quality TEXT,
              created_at INTEGER NOT NULL
            )
          ''');
          // [Luolin] v3：健康趋势历史表
          await db.execute('CREATE TABLE IF NOT EXISTS health_history ('
            'hkey TEXT PRIMARY KEY, rates TEXT NOT NULL, updated_at INTEGER NOT NULL)');
        },
        // 单向升级：新版加列在这里；高版本由 onUpgrade 拒绝(见下)。
        onUpgrade: (db, old, now) async {
          if (old > now) throw StateError('治理库版本($old)高于应用($now)，拒绝读写');
          // [Luolin] v1→v2：新增URL缓存表（单向升级）
          if (old < 2) {
            await db.execute('CREATE TABLE IF NOT EXISTS lin_url_cache ('
              'song_id TEXT PRIMARY KEY, url TEXT NOT NULL, '
              'quality TEXT, created_at INTEGER NOT NULL)');
          }
          // [Luolin] v2→v3：健康趋势历史表
          if (old < 3) {
            await db.execute('CREATE TABLE IF NOT EXISTS health_history ('
              'hkey TEXT PRIMARY KEY, rates TEXT NOT NULL, updated_at INTEGER NOT NULL)');
          }
        },
      ),
    );
    return _db!;
  }

  /// 载入所有持久化等级到状态机。
  Future<void> loadInto(LinAliveStateMachine sm) async {
    try {
      final db = await _open();
      final rows = await db.query('alive_level');
      for (final r in rows) {
        final id = r['song_id'] as String;
        final lv = LinAliveLevel.values[(r['level'] as int).clamp(0, LinAliveLevel.values.length - 1)];
        sm.restore(id, lv);
      }
      debugPrint('[LinGov] 载入存活等级 ${rows.length} 条');
    } catch (e) { debugPrint('[LinGov] load 失败(忽略): $e'); }
  }

  /// 保存单个等级（状态机事件驱动调用）。
  Future<void> saveLevel(String songId, LinAliveLevel level) async {
    try {
      final db = await _open();
      await db.insert('alive_level', {
        'song_id': songId, 'level': level.index,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (e) { debugPrint('[LinGov] save 失败(忽略): $e'); }
  }

  // ===== [Luolin] URL跨会话缓存（v2）=====
  static const urlCacheTtl = Duration(minutes: 25);
  /// [Luolin] T-047：距过期不足这么多秒就当作已过期——提前静默续期，
  /// 避免「取到直链时还剩 20 秒，播到一半断流」（TRD §24 要求提前 30~60s 刷新）。
  static const Duration urlRenewAhead = Duration(seconds: 60);

  /// 读缓存URL（TTL内有效，跨会话复用），失效返回null。
  Future<String?> getCachedUrl(String songId) async {
    final e = await getCachedEntry(songId);
    return e?.url;
  }

  /// [XY] v0.1.1：读缓存条目（含**实际音质**）。
  ///
  /// 为什么必须带 quality：缓存命中时若把 `quality` 谎报成「本次请求的音质」，
  /// 就会出现「上次降到 320k、这次显示 flac」—— 直接违反红线 R-1（永不虚标音质）。
  Future<({String url, String? quality})?> getCachedEntry(String songId) async {
    try {
      final db = await _open();
      final rows = await db.query('lin_url_cache',
        where: 'song_id = ?', whereArgs: [songId], limit: 1);
      if (rows.isEmpty) return null;
      final created = rows.first['created_at'] as int;
      // [Luolin] T-047：用校正后的时钟判断，并提前 renewAhead 视为过期（触发重取）
      final now = ClockSkewService.instance.now();
      final age = now.difference(DateTime.fromMillisecondsSinceEpoch(created));
      if (age > urlCacheTtl - urlRenewAhead) return null;
      final url = rows.first['url'] as String?;
      if (url == null || url.isEmpty) return null;
      return (url: url, quality: rows.first['quality'] as String?);
    } catch (e) { debugPrint('[LinGov] getUrl 失败(忽略): $e'); return null; }
  }

  /// [XY] v0.1.1：作废某首歌的直链缓存。
  ///
  /// 用于「缓存还在 TTL 内，但这条链接已经播不动」的情况（链接会提前失效）。
  /// 只删缓存行，不动用户数据（红线 R-3）。
  Future<void> deleteCachedUrl(String songId) async {
    try {
      final db = await _open();
      await db.delete('lin_url_cache', where: 'song_id = ?', whereArgs: [songId]);
      debugPrint('[LinGov] 作废直链缓存: $songId');
    } catch (e) { debugPrint('[LinGov] deleteUrl 失败(忽略): $e'); }
  }

  /// [Luolin] 读全部 URL 缓存（一键探测的本地样本池）。
  Future<List<Map<String, dynamic>>> getAllCachedUrls() async {
    try {
      final db = await _open();
      final rows = await db.query('lin_url_cache');
      return rows;
    } catch (e) { debugPrint('[LinGov] getAllUrls 失败(忽略): $e'); return const []; }
  }
  Future<void> saveUrl(String songId, String url, String? quality) async {
    try {
      final db = await _open();
      await db.insert('lin_url_cache', {
        'song_id': songId, 'url': url, 'quality': quality,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (e) { debugPrint('[LinGov] saveUrl 失败(忽略): $e'); }
  }


  
  // ===== [Luolin] 健康趋势历史（v3）=====
  /// 载入 scriptId|platform -> 成功率历史序列。
  Future<Map<String, List<double>>> loadHealthHistory() async {
    final out = <String, List<double>>{};
    try {
      final db = await _open();
      final rows = await db.query('health_history');
      for (final r in rows) {
        final rates = (r['rates'] as String).split(',').where((s) => s.isNotEmpty);
        out[r['hkey'] as String] = rates.map((s) => double.tryParse(s) ?? 0.0).toList();
      }
      debugPrint('[LinGov] 载入健康历史 ${out.length} 条');
    } catch (e) { debugPrint('[LinGov] loadHistory 失败(忽略): $e'); }
    return out;
  }

  /// 保存单个 源×平台 的成功率历史（最多12条）。
  Future<void> saveHealthHistory(String hkey, List<double> rates) async {
    try {
      final db = await _open();
      final trimmed = rates.length > 12 ? rates.sublist(rates.length - 12) : rates;
      await db.insert('health_history', {
        'hkey': hkey, 'rates': trimmed.join(','),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (e) { debugPrint('[LinGov] saveHistory 失败(忽略): $e'); }
  }

Future<void> deleteLevel(String songId) async {
    try { final db = await _open(); await db.delete('alive_level', where: 'song_id = ?', whereArgs: [songId]); }
    catch (e) { debugPrint('[LinGov] delete 失败(忽略): $e'); }
  }
}