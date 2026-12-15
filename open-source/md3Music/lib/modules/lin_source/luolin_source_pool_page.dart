import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/layout/page_layout.dart';
import '../../core/services/xy_event.dart';
import '../../core/theme/app_dimens.dart';
import '../../core/utils/app_text_context_menu.dart';
import '../../services/lin/luolin_source_service.dart';
import '../../services/lin/luolin_source_bootstrap.dart'; // [XY] v0.1.1 默认禁用源解析
import '../../services/lin/lin_source_updater.dart'; // [Luolin] 内置源在线更新
import '../../services/xy_bridge/xy_diag.dart'; // [XY] v0.1.9 更新过程可见
import '../../widgets/scroll_aware_app_bar.dart';
import '../../widgets/lin_source_visualization.dart'; // [Luolin] 音源页可视化组件
import '../../services/lin/lin_metrics.dart'; // [XY] v0.1.10 取链耗时指标
import '../../services/lin/lin_probe_all_service.dart'; // [Luolin] 一键探测
import '../../services/lin/lin_source_validator.dart'; // [Luolin] T-045 导入校验
import '../../services/lin/lin_source_verifier.dart'; // [Luolin] T-045 运行时验证
import '../../services/lin/lin_source_audit.dart'; // [Luolin] T-045 审计
import '../../services/lin/lin_source_registry.dart';
import 'lin_dev_console_page.dart'; // [Luolin] T-059 调试面板 // [Luolin] T-055 导入源注册表
import '../../services/lin/lin_source_guidance.dart'; // [Luolin] 步3 引导判定
import '../../services/lin/lin_source_update_service.dart'; // [Luolin] T-055 更新检查
import '../../data/repositories/candidate_pool.dart'; // [Luolin] 逐歌候选池
import '../settings/settings_group_heading.dart';

/// 落雪音源池（F-026 / 决策 R35）。
///
/// 定位：**独立一等公民页面**（PRD:281 明写"非设置二级页"）。
/// 与"酷狗源"**同级**——本页管理的是落雪源，不是酷狗的补充。
///
/// 功能对齐 R16② 全量：源列表 / 启停 / 排序 / 健康度 / 导入（URL + 文件）/ 更新 / 信任分级 / 删除。
///
/// UI 以可视化面板为主（2026-11-29）：落雪源健康仪表 + 音源健康度矩阵/趋势 + 逐歌候选池，
/// 下方保留原有设置项（启停/排序/导入/删除）。可视化组件见 lin_source_visualization.dart。
class LuolinSourcePoolPage extends StatefulWidget {
  const LuolinSourcePoolPage({super.key});

  @override
  State<LuolinSourcePoolPage> createState() => _LuolinSourcePoolPageState();
}

/// 信任分级（R16② 要求「信任分级」）。
enum LinTrust { builtin, imported }

class _SourceEntry {
  _SourceEntry({
    required this.id,
    required this.fileName,
    required this.displayName,
    required this.version,
    required this.author,
    required this.description,
    required this.sizeBytes,
    required this.trust,
    required this.sources,
    this.enabled = true, // 持久化的启停状态在 _applyPersistedOrder 里覆盖
    this.assetPath,
  });

  final String id;
  final String fileName;
  final String displayName;
  final String version;
  final String author;
  final String description;
  final int sizeBytes;
  final LinTrust trust;

  /// 导入源：本地文件绝对路径；内置源为 null
  final String? assetPath;
  Map<String, dynamic> sources;
  bool enabled;
  String? error;

  bool get isBuiltin => trust == LinTrust.builtin;

  /// 解析落雪脚本头部元信息（约定：/*! @name ... @version ... @author ... */）。
  static Map<String, String> parseMeta(String script) {
    final out = <String, String>{};
    final head = script.length > 2000 ? script.substring(0, 2000) : script;
    for (final key in const ['name', 'version', 'author', 'description']) {
      final m = RegExp('@' + key + r'\s+([^\r\n*]+)').firstMatch(head);
      if (m != null) out[key] = m.group(1)!.trim();
    }
    return out;
  }
}

class _LuolinSourcePoolPageState extends State<LuolinSourcePoolPage> {
  final List<_SourceEntry> _entries = [];
  bool _loading = true;
  bool _busy = false;

  /// [XY] v0.1.9：脚本在线更新用**独立**标志。
  ///
  /// 之前复用 `_busy`，而冷启动后巡检会长时间占用它（34 个源×平台逐个探活，
  /// 真机实测要几分钟）。结果就是用户点「在线更新脚本」毫无反应 —— 连 toast 都没有。
  /// 更新脚本与巡检互不冲突，不该共用一把锁。
  bool _updatingScripts = false;
  String? _pageError;
  // [Luolin] 一键探测状态
  bool _probingAll = false;
  String _probePhase = '';

  static const _kOrder = 'luolin_source_order';
  static const _kDisabled = 'luolin_source_disabled';
  static const _kBuiltinDir = 'assets/lin/sources/';

  /// [XY] v0.2.4：健康度、候选池、播放指标任一更新都立即刷新可视化。
  /// 以前只监听健康度：候选池/成功率要等下一次健康事件或页面重建才变，存在滞后。
  late final Listenable _liveSignals = Listenable.merge([
    LuolinSourceService.healthRevision,
    LuolinSourceService.configRevision,
    CandidatePool.revision,
    LinMetrics.revision,
  ]);

  @override
  void initState() {
    super.initState();
    _liveSignals.addListener(_onLiveSignals);
    _load();
  }

  void _onLiveSignals() {
    // 治理页/其它入口启停源后，本页已加载能力的条目同步开关状态。
    final svc = LuolinSourceService.instance;
    for (final e in _entries) {
      if (e.sources.isNotEmpty) {
        e.enabled = svc.enabledScripts.contains(e.id);
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _liveSignals.removeListener(_onLiveSignals);
    super.dispose();
  }

  Future<Directory> _importDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(base.path + '/luolin_sources');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 扫描内置（asset）+ 导入（私有目录），再应用持久化的顺序与启停。
  Future<void> _load() async {
    // [XY] v0.1.49：音源池加载埋点 —— 记录「用户实际启用了几个源」。
    // 这是排查「为什么只有 xinghai 在抢答」的第一手数据：
    // 如果 total 是 6 但 enabled 只有 1，问题在用户配置而非调度器。
    final loadSw = Stopwatch()..start();
    try {
      final loaded = <_SourceEntry>[];

      // --- 内置源：扫 AssetManifest ---
      try {
        final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
        final builtin =
            manifest
                .listAssets()
                .where((a) => a.startsWith(_kBuiltinDir) && a.endsWith('.js'))
                .toList()
              ..sort();
        for (final a in builtin) {
          final text = await rootBundle.loadString(a);
          final meta = _SourceEntry.parseMeta(text);
          final name = a.split('/').last;
          final id = 'builtin:' + name.replaceAll('.js', '');
          loaded.add(
            _SourceEntry(
              id: id,
              fileName: name,
              displayName: meta['name'] ?? name,
              version: meta['version'] ?? '-',
              author: meta['author'] ?? '-',
              description: meta['description'] ?? '',
              sizeBytes: utf8.encode(text).length,
              trust: LinTrust.builtin,
              sources: const {},
            ),
          );
        }
      } catch (e) {
        debugPrint('[LinPool] 内置源扫描失败: $e');
      }

      // --- 导入源：扫私有目录 ---
      final dir = await _importDir();
      final files = await dir
          .list()
          .where((e) => e is File && e.path.toLowerCase().endsWith('.js'))
          .cast<File>()
          .toList();
      files.sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final text = await f.readAsString();
        final meta = _SourceEntry.parseMeta(text);
        final name = f.uri.pathSegments.last;
        final id = 'import:' + name.replaceAll('.js', '');
        loaded.add(
          _SourceEntry(
            id: id,
            fileName: name,
            displayName: meta['name'] ?? name,
            version: meta['version'] ?? '-',
            author: meta['author'] ?? '-',
            description: meta['description'] ?? '',
            sizeBytes: await f.length(),
            trust: LinTrust.imported,
            assetPath: f.path,
            sources: const {},
          ),
        );
      }

      await _applyPersistedOrder(loaded);

      if (!mounted) return;
      setState(() {
        _entries
          ..clear()
          ..addAll(loaded);
        _loading = false;
      });
      // [XY] v0.1.49：源池快照（数量 + 启用数 + 耗时）。
      loadSw.stop();
      XyEvent.log('source.pool', {
        'total': loaded.length,
        'on': loaded.where((e) => e.enabled).length,
        'ms': loadSw.elapsedMilliseconds,
        'off': loaded.where((e) => !e.enabled).map((e) => e.id).take(6).join(','),
      });

      for (final e in loaded) {
        unawaited(_probe(e));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pageError = '读取音源失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _applyPersistedOrder(List<_SourceEntry> list) async {
    final prefs = await SharedPreferences.getInstance();
    final order = prefs.getStringList(_kOrder) ?? const <String>[];
    // [XY] v0.1.1：与启动引导共用同一解析（含首次运行的默认禁用），
    // 否则会出现「页面显示启用、启动时被跳过」。
    final disabled = await LuolinSourceBootstrap.resolveDisabled(prefs);

    if (order.isNotEmpty) {
      final idx = <String, int>{};
      for (var i = 0; i < order.length; i++) {
        idx[order[i]] = i;
      }
      list.sort((a, b) {
        final ia = idx[a.id] ?? 9999;
        final ib = idx[b.id] ?? 9999;
        return ia.compareTo(ib);
      });
    }
    for (final e in list) {
      e.enabled = !disabled.contains(e.id);
    }
  }

  Future<void> _persistState() async {
    // [XY] v0.1.55：**_entries 未加载完成时绝不写盘**。
    //
    // ## 这是个真隐患
    //
    // `_move` / `_toggle` 都会调 `_persistState()`。如果它们在 `_load` 完成前触发
    // （`_entries` 还是空列表），`disabledIds` 会算成 `[]` 并被写进 `_kDisabled`——
    // 效果等同于**把所有源全部启用**，而用户毫无感知，下次冷启动才会显形。
    //
    // 与 `loadScript` 的禁用闸门（v0.1.55）配套：那道闸门挡住「加载后误启用」，
    // 这道挡住「配置被清空」。
    if (_entries.isEmpty) {
      debugPrint('[LinPool] 跳过写盘：_entries 尚未加载');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kOrder, _entries.map((e) => e.id).toList());
    final disabledIds =
        _entries.where((e) => !e.enabled).map((e) => e.id).toList();
    await prefs.setStringList(_kDisabled, disabledIds);
    // [XY] v0.1.49：**音源启停 / 排序变更** —— 用户最关键的治理配置。
    // 之前完全无记录：源被意外禁用后，日志里只能看到「某源不参与」，查不出原因。
    XyEvent.log('source.pool', {
      'act': 'persist',
      'total': _entries.length,
      'on': _entries.length - disabledIds.length,
      'off': disabledIds.take(6).join(','),
    });
  }

  /// 读取脚本正文（内置走 asset，导入走文件）。
  Future<String> _readScript(_SourceEntry e) async {
    if (e.isBuiltin) {
      return rootBundle.loadString(_kBuiltinDir + e.fileName);
    }
    return File(e.assetPath!).readAsString();
  }

  /// 加载进运行时并读回能力与健康度（失败如实展示）。
  Future<void> _probe(_SourceEntry e) async {
    if (!e.enabled) return;
    setState(() => e.error = null);
    try {
      final text = await _readScript(e);
      final caps = await LuolinSourceService.instance
          .loadScript(e.id, text)
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() {
        e.sources = caps;
        e.error = null;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => e.error = err.toString().replaceFirst('Bad state: ', ''));
    }
  }
  // ---------------- 导入 ----------------

  Future<void> _importFromFile() async {
    XyEvent.log('source.import', {'stage': 'begin'});
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: '选择落雪音源脚本',
        type: FileType.custom,
        allowedExtensions: const ['js'],
      );
      if (picked.isEmpty) return;
      final dir = await _importDir();
      var n = 0;
      final problems = <String>[];
      for (final pf in picked) {
        final path = pf.path;
        if (path == null || path.isEmpty) continue;
        final text = await File(path).readAsString();
        // [Luolin] T-045 ① 结构校验（对齐上游 utils.ts 规则）
        final v = LinSourceValidator.validate(text);
        if (!v.ok || v.info == null) {
          problems.add('${pf.name}：${v.firstError}');
          await LinSourceAudit.log(
            LinAuditAction.reject,
            sourceId: 'file:${pf.name}',
            name: pf.name,
            detail: v.firstError,
          );
          continue;
        }
        final info = v.info!;
        final id = 'import:${info.shortHash}';
        // [Luolin] T-045 ② 运行时验证：真加载一次，确认能声明平台能力
        final ver = await LinSourceVerifier.verify(scriptId: id, script: text);
        if (!ver.ok) {
          problems.add('${info.name}：${ver.error}');
          await LinSourceAudit.log(
            LinAuditAction.reject,
            sourceId: id,
            name: info.name,
            detail: ver.error,
            sizeBytes: info.sizeBytes,
            sha256: info.sha256,
          );
          continue;
        }
        final safe = info.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        await File(dir.path + '/' + safe + '.js').writeAsString(text);
        await LinSourceRegistry.record(
          LinSourceRecord(
            sourceId: id,
            sourceUrl: '',
            name: info.name,
            version: info.version,
            sizeBytes: info.sizeBytes,
            sha256: info.sha256,
            importedAt: DateTime.now(),
          ),
        );
        await LinSourceAudit.log(
          LinAuditAction.importFile,
          sourceId: id,
          name: info.name,
          sizeBytes: info.sizeBytes,
          sha256: info.sha256,
          detail: '平台=${ver.platforms.join(',')}',
        );
        n++;
      }
      if (!mounted) return;
      if (problems.isEmpty) {
        _toast(n > 0 ? '已导入 $n 个音源' : '未导入任何文件');
      } else {
        _toast(
          n > 0
              ? '已导入 $n 个，跳过 ${problems.length} 个：${problems.first}'
              : '导入被拒绝：${problems.first}',
        );
      }
      await _reload();
    } catch (e) {
      if (!mounted) return;
      _toast('导入失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 从链接导入（R16② 要求 URL 导入）。
  Future<void> _importFromUrl() async {
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctl = TextEditingController();
        return AlertDialog(
          title: const Text('从链接导入音源'),
          content: TextField(
            controller: ctl,
            autofocus: true,
            // 统一右键/长按菜单（项目规则：每个 TextField 都要接）
            contextMenuBuilder: buildAppTextContextMenu,
            maxLines: 1,
            decoration: const InputDecoration(
              labelText: '音源脚本地址',
              hintText: 'https://…/source.js',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()),
              child: const Text('导入'),
            ),
          ],
        );
      },
    );
    if (url == null || url.isEmpty) return;
    // [Luolin] T-045：仅 HTTPS，且拒绝内网/回环目标。
    final urlError = LinSourceValidator.validateImportUrl(url);
    if (urlError != null) {
      _toast(urlError);
      await LinSourceAudit.log(
        LinAuditAction.reject,
        sourceId: 'url:$url',
        detail: urlError,
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final resp = await HttpClient()
          .getUrl(Uri.parse(url))
          .then((r) {
            r.headers.set('user-agent', 'luolin/0.0.1');
            return r.close();
          })
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        throw StateError('HTTP ${resp.statusCode}');
      }
      final text = await resp.transform(utf8.decoder).join();
      // [Luolin] T-045 ① 结构校验（替代原「含 lx. 字样」的弱检查）
      final v = LinSourceValidator.validate(text);
      if (!v.ok || v.info == null) {
        await LinSourceAudit.log(
          LinAuditAction.reject,
          sourceId: 'url:$url',
          detail: v.firstError,
        );
        throw StateError(v.firstError);
      }
      final info = v.info!;
      final id = 'import:' + info.shortHash;
      // [Luolin] T-045 ② 运行时验证：真加载一次确认可声明平台
      final ver = await LinSourceVerifier.verify(scriptId: id, script: text);
      if (!ver.ok) {
        await LinSourceAudit.log(
          LinAuditAction.reject,
          sourceId: id,
          name: info.name,
          detail: ver.error,
          sizeBytes: info.sizeBytes,
          sha256: info.sha256,
        );
        throw StateError(ver.error);
      }
      final safe = info.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final dir = await _importDir();
      await File(dir.path + '/' + safe + '.js').writeAsString(text);
      await LinSourceRegistry.record(
        LinSourceRecord(
          sourceId: id,
          sourceUrl: url,
          name: info.name,
          version: info.version,
          sizeBytes: info.sizeBytes,
          sha256: info.sha256,
          importedAt: DateTime.now(),
        ),
      );
      await LinSourceAudit.log(
        LinAuditAction.importUrl,
        sourceId: id,
        name: info.name,
        sizeBytes: info.sizeBytes,
        sha256: info.sha256,
        detail: '平台=' + ver.platforms.join(',') + ' 来源=' + url,
      );
      if (!mounted) return;
      _toast('已导入：' + info.name);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      _toast('导入失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    LuolinSourceService.instance.clearAll();
    await _load();
  }

  // ---------------- 操作 ----------------

  Future<void> _remove(_SourceEntry e) async {
    if (e.isBuiltin) {
      _toast('内置源不可删除，可关闭启用');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除音源'),
        content: Text('确定删除「${e.displayName}」吗？\n\n只会删除本地脚本文件，不影响任何歌单或播放数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final f = File(e.assetPath!);
      if (await f.exists()) await f.delete();
      LuolinSourceService.instance.unregister(e.id);
      setState(() => _entries.remove(e));
      await _persistState();
      await LinSourceRegistry.remove(e.id);
      await LinSourceAudit.log(
        LinAuditAction.delete,
        sourceId: e.id,
        name: e.displayName,
        sizeBytes: e.sizeBytes,
      );
      _toast('已删除');
    } catch (err) {
      _toast('删除失败：$err');
    }
  }

  void _toggle(_SourceEntry e, bool v) {
    setState(() => e.enabled = v);
    unawaited(
      LinSourceAudit.log(
        v ? LinAuditAction.enable : LinAuditAction.disable,
        sourceId: e.id,
        name: e.displayName,
      ),
    );
    final svc = LuolinSourceService.instance;
    if (v) {
      svc.enableScript(e.id);
      unawaited(_probe(e));
    } else {
      svc.disableScript(e.id);
    }
    unawaited(_persistState());
  }

  /// 排序（R16② 要求）：上移/下移，作为并列展示与取链时的权重顺序。
  void _move(_SourceEntry e, int delta) {
    final i = _entries.indexOf(e);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= _entries.length) return;
    setState(() {
      final t = _entries[i];
      _entries[i] = _entries[j];
      _entries[j] = t;
    });
    unawaited(_persistState());
  }

  Future<void> _update(_SourceEntry e) async {
    // [Luolin] T-055 导入源更新：按注册表里的来源地址检查，**必须用户确认**（禁止静默更新）。
    if (!e.isBuiltin) {
      setState(() => _busy = true);
      final check = await LinSourceUpdateService.check(sourceId: e.id);
      if (!mounted) return;
      setState(() => _busy = false);
      if (!check.ok) {
        _toast(check.error);
        await _probe(e);
        return;
      }
      if (!check.hasUpdate) {
        _toast(
          '已是最新${check.newInfo != null && check.newInfo!.version.isNotEmpty ? '（v${check.newInfo!.version}）' : ''}',
        );
        await _probe(e);
        return;
      }
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('发现新版本'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '「${e.displayName}」可更新，差异如下：',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              for (final line in check.diffLines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Text(
                    '· ' + line,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              const SizedBox(height: 8),
              const Text(
                '更新会用新脚本覆盖当前文件；已下载的歌曲不受影响。',
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('更新'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      setState(() => _busy = true);
      final applied = await LinSourceUpdateService.apply(
        sourceId: e.id,
        filePath: e.assetPath ?? '',
        check: check,
        name: e.displayName,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(applied ? '已更新到新版本' : '更新失败，已保留原脚本');
      if (applied) {
        await _reload();
      } else {
        await _probe(e);
      }
      return;
    }
    // [Luolin] 内置源：先强制拉最新脚本缓存，再重载（asset快照→在线最新版）
    if (e.isBuiltin &&
        LinSourceUpdater.urls.containsKey(e.fileName.replaceAll('.js', ''))) {
      // [XY] v0.1.9：更新过程与结果都要可见 —— 之前只有 debugPrint，
      // 通道断了也看不出来（真机上等于「点了没反应」）。
      _toast('正在拉取最新音源脚本…');
      final n = await LinSourceUpdater.instance.refreshAll(
        force: true,
        onLog: XyDiag.log,
      );
      if (!mounted) return;
      final total = LinSourceUpdater.urls.length;
      if (n > 0) {
        _toast('已更新 $n/$total 个源，重启生效');
      } else {
        _toast('更新失败：所有镜像入口都不可用（详见诊断日志）');
      }
    }
    await _probe(e);
    if (!mounted) return;
    _toast(e.error == null ? '已更新：${e.displayName}' : '更新失败：${e.error}');
  }

  /// [XY] v0.1.9：一键拉取全部内置源的最新脚本。
  ///
  /// 与「导入音源文件」的区别：这条路不需要用户离开 App，
  /// 而且覆盖的是我们随包内置的 9 个源（走镜像，失败会明确告知）。
  Future<void> _updateBuiltinScripts() async {
    if (_updatingScripts) return;
    setState(() => _updatingScripts = true);
    _toast('正在拉取最新音源脚本…');
    try {
      final n = await LinSourceUpdater.instance.refreshAll(
        force: true,
        // 双写：logcat 便于现场排查（与 [LinBoot]/[LinScript] 一致），
        // 诊断日志文件供用户导出。XyDiag.log 在 release 下只写文件，
        // 而「更新通道到底通不通」是必须能当场看见的结论。
        onLog: (m) {
          debugPrint(m);
          XyDiag.log(m);
        },
      );
      if (!mounted) return;
      final total = LinSourceUpdater.urls.length;
      if (n > 0) {
        _toast('已更新 $n/$total 个源，重启生效');
      } else {
        _toast('更新失败：所有镜像入口都不可用（详见诊断日志）');
      }
      await _reload();
    } finally {
      if (mounted) setState(() => _updatingScripts = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
  // ---------------- 展示辅助 ----------------

  String _fmtSize(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return (b / 1024).toStringAsFixed(1) + ' KB';
    return (b / 1024 / 1024).toStringAsFixed(1) + ' MB';
  }

  /// 能力摘要：平台 + 支持的音质。
  String _capText(_SourceEntry e) {
    if (e.error != null) return '不可用：${e.error}';
    if (e.sources.isEmpty) return e.enabled ? '正在读取能力…' : '已关闭';
    final parts = <String>[];
    for (final kv in e.sources.entries) {
      final qs =
          (kv.value['qualitys'] as List?)?.cast<String>() ?? const <String>[];
      parts.add(kv.key.toUpperCase() + (qs.isEmpty ? '' : ' ' + qs.join('/')));
    }
    return parts.join(' · ');
  }

  /// 健康度摘要：成功率 + 熔断态（R16② 要求）。
  String _healthText(_SourceEntry e) {
    if (e.sources.isEmpty) return '';
    final svc = LuolinSourceService.instance;
    var ok = 0;
    var total = 0;
    var open = 0;
    for (final platform in e.sources.keys) {
      final h = svc.healthOf(e.id, platform);
      if (h.totalOk + h.totalFail == 0) continue;
      ok += h.totalOk;
      total += h.totalOk + h.totalFail;
      if (h.isOpen) open++;
    }
    if (total == 0) return '尚无取链记录';
    final rate = (ok * 100 / total).round();
    final base = '成功率 $rate%（$ok/$total）';
    // [Luolin] 巡检闭环（T-081）：任一平台超24h未验证 → 提示待验证/引导重导入，
    // 但只标注不删除（R-5）。
    final stale = e.sources.keys.any(
      (p) => svc.healthOf(e.id, p).needsRevalidation,
    );
    var text = open > 0 ? '$base · $open 个平台熔断中' : base;
    if (stale) text += ' · ⚠️待验证';
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final svc = LuolinSourceService.instance;
    final enabledCount = _entries.where((e) => e.enabled).length;

    return Scaffold(
      // [Luolin] R35 / F-026：本页是主导航第六个 Tab（一等公民），
      // 因此必须用 ScrollAwareAppBar + tabId，让标题按 centerPageTitle 左对齐、
      // 且不出现返回键（与发现/收藏/LaunchPad/本地音乐/我的 完全同级）。
      appBar: ScrollAwareAppBar(
        tabId: 'lin_sources',
        title: '落雪音源',
        actions: [
          PopupMenuButton<String>(
            tooltip: '导入音源',
            icon: const Icon(Icons.add),
            enabled: !_busy,
            onSelected: (v) {
              if (v == 'file') {
                unawaited(_importFromFile());
              } else if (v == 'url') {
                unawaited(_importFromUrl());
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'file', child: Text('从文件导入（.js）')),
              PopupMenuItem(value: 'url', child: Text('从链接导入')),
            ],
          ),
        ],
      ),
      body: ContentWidth(
        maxWidth: AppLayout.readableMaxWidth,
        child: _pageError != null
            ? Center(child: Text(_pageError!))
            : _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                children: [
                  // [Luolin] 三大可视化（融合版设计 2026-11-29）
                  ..._buildVisualization(context, svc),
                  const SizedBox(height: 8),
                  SettingsGroupHeading('落雪源', first: true),
                  SwitchListTile(
                    title: const Text('启用落雪源'),
                    subtitle: const Text(
                      '落雪源是唯一的取链来源：搜索与播放都走这里。'
                      '同曲多源都有时只显示一条，按匹配度取最优。',
                    ),
                    value: svc.enabled,
                    onChanged: (v) => setState(() => svc.enabled = v),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Text(
                      '已启用 $enabledCount / ${_entries.length} 个源',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),

                  SettingsGroupHeading('内置音源'),
                  ..._buildGroup(LinTrust.builtin, theme, colors),

                  SettingsGroupHeading('导入的音源'),
                  ..._buildGroup(LinTrust.imported, theme, colors),

                  // [Luolin] F-027 音源治理可视化面板（健康度/候选池/音源池）
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.hub_outlined),
                      title: const Text('音源治理'),
                      subtitle: const Text('可视化查看健康度、候选池、音源池并管理'),
                      onTap: () => Navigator.of(
                        context,
                        rootNavigator: true,
                      ).pushNamed('/lin_governance'),
                      // [Luolin] T-059 隐藏入口：长按进开发者调试面板（无可见入口，避免误触）
                      onLongPress: () => LinDevConsolePage.open(context),
                    ),
                  ),

                  // [Luolin] F-015 全源可用性面板入口（只读）
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.health_and_safety_outlined),
                      title: const Text('全源可用性'),
                      subtitle: const Text('查看各落雪源的可用性与健康度（只读）'),
                      onTap: () => Navigator.of(
                        context,
                        rootNavigator: true,
                      ).pushNamed('/lin_source_health'),
                    ),
                  ),

                  // [Luolin] T-093 本地混合歌单已改到"我的收藏"页（用户无感），此处不再放特殊入口。
                  SettingsGroupHeading('关于音源'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: SelectableText(
                      '· 落雪源来自社区第三方脚本（音源内核来自落雪 LX Music）。\n'
                      '· 落雪源是唯一的取链来源，结果单一去重，不并列多源。\n'
                      '· 脚本只在本机隔离运行时内执行，只用于取播放链接，不读取账号与歌单。\n'
                      '· 源失效是常态（服务下线、版权变动），失效时可关闭或替换。\n'
                      '· 停用或删除音源不会删除任何歌单与播放数据。',
                      contextMenuBuilder: buildAppTextContextMenu,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// [Luolin] 步3 导入引导卡：源不够用时给出**可操作出口**（导入/重测），
  /// 而不是只让用户看一片红色的健康度。文案必须说清「为什么」和「怎么办」。
  Widget _buildGuidanceCard(
    ColorScheme cs, {
    required int okCombos,
    required int totalCombos,
    required bool probedEmpty,
  }) {
    final tt = Theme.of(context).textTheme;
    final reason = LinSourceGuidance.reason(
      okCombos: okCombos,
      totalCombos: totalCombos,
      probedEmpty: probedEmpty,
    );
    final actionStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 42)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      visualDensity: VisualDensity.compact,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: .55)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: cs.tertiaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 21,
                    color: cs.onTertiaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '当前可用音源不足',
                        style: tt.titleSmall?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        reason,
                        style: tt.bodySmall?.copyWith(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '社区音源会随服务下线而失效。先尝试在线更新脚本；仍不可用时再导入新的音源。',
              style: tt.bodySmall?.copyWith(
                fontSize: 12,
                height: 1.4,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  style: actionStyle,
                  onPressed: _updatingScripts
                      ? null
                      : () => unawaited(_updateBuiltinScripts()),
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  label: const Text('在线更新'),
                ),
                OutlinedButton.icon(
                  style: actionStyle,
                  onPressed: _busy ? null : () => unawaited(_importFromFile()),
                  icon: const Icon(Icons.file_open_outlined, size: 18),
                  label: const Text('导入文件'),
                ),
                OutlinedButton.icon(
                  style: actionStyle,
                  onPressed: _busy ? null : () => unawaited(_importFromUrl()),
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: const Text('从链接导入'),
                ),
                if (!_probingAll)
                  TextButton.icon(
                    style: actionStyle,
                    onPressed: () => unawaited(_runProbeAll()),
                    icon: const Icon(Icons.radar_rounded, size: 18),
                    label: const Text('重新探测'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: .55),
            ),
            const SizedBox(height: 10),
            _resolveMetricsLine(cs),
          ],
        ),
      ),
    );
  }

  /// [XY] v0.1.10：取链耗时与成功率一行摘要。
  ///
  /// 之前只有「可用/不可用」，用户体感里的「点了半天才响」完全不可量化，
  /// 改优也就没有基线。这里给 P50/P90 与成功率，样本是最近 200 次真实取链
  /// （不含搜索着色/体检这类观测性调用）。
  Widget _resolveMetricsLine(ColorScheme cs) {
    final m = LinMetrics.instance.snapshot();
    String fmt(int ms) => ms >= 1000
        ? (ms / 1000).toStringAsFixed(1) + 's'
        : ms.toString() + 'ms';
    final text = m.isEmpty
        ? '取链耗时：暂无样本（播放一首歌后出现）'
        : '取链 P50 ' +
              fmt(m.p50) +
              ' · P90 ' +
              fmt(m.p90) +
              ' · 成功率 ' +
              m.okRateLabel +
              '（近 ' +
              m.sampleCount.toString() +
              ' 次）' +
              (m.slowest.isEmpty
                  ? ''
                  : ' · 最慢 ' +
                        m.slowest.first.key +
                        ' ' +
                        fmt(m.slowest.first.value));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.speed_rounded,
            size: 14,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  /// [Luolin] 三大可视化：落雪源健康仪表 + 音源健康度(矩阵+趋势) + 逐歌候选池。
  /// [Luolin] 三大可视化：落雪源健康仪表 + 音源健康度(矩阵+趋势) + 逐歌候选池。
  /// 数据源：loadedScripts=声明能力(全部源×平台)，healthSnapshot=已探测结果。
  /// [Luolin] 一键探测：所有源×平台 + 本地缓存URL，带进度反馈。
  Future<void> _runProbeAll() async {
    if (_probingAll) return;
    setState(() {
      _probingAll = true;
      _probePhase = '准备中';
    });
    final r = await LinProbeAllService.instance.probeAll(
      onProgress: (phase, done, total) {
        if (mounted) setState(() => _probePhase = '$phase $done/$total');
      },
    );
    if (!mounted) return;
    setState(() {
      _probingAll = false;
      _probePhase = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '探测完成：源 ${r.sourceOk}/${r.sourceTotal} · 缓存 ${r.cacheOk}/${r.cacheTotal} 可用',
        ),
      ),
    );
    if (mounted) setState(() {}); // 刷新可视化数据
  }

  List<Widget> _buildVisualization(BuildContext context, dynamic svc) {
    final cs = Theme.of(context).colorScheme;
    final healthAll = (svc.healthSnapshot() as List<LinHealthSnapshot>);
    final pool = CandidatePool.instance.snapshot();
    final healthByKey = {
      for (final h in healthAll) h.scriptId + '|' + h.platform: h,
    };
    // 全部已加载源（列表展示用，含已禁用源）
    final declared = svc.loadedScripts as Map<String, Map<String, dynamic>>;
    final activeIds = svc.enabledScripts as Set<String>;
    // [XY] v0.2.3：健康分只统计「当前启用」的源×平台。
    // 之前把已禁用源的旧失败也平均进来，用户关掉坏源后分数仍不回升。
    final activeDeclared = <String, Map<String, dynamic>>{
      for (final e in declared.entries)
        if (activeIds.contains(e.key)) e.key: e.value,
    };
    final health = healthAll
        .where(
          (h) =>
              activeIds.contains(h.scriptId) &&
              (declared[h.scriptId]?.containsKey(h.platform) ?? false),
        )
        .toList();
    // 健康分：只统计已探测的组合，避免未探测组合被当成 0 分。
    // 但在巡检尚未覆盖全部组合时，页面会把它标成「探测中」，不显示半成品分数。
    final probed = health.where((h) => h.totalOk + h.totalFail > 0).toList();
    final avg = probed.isEmpty
        ? 0.0
        : probed.map((h) => h.successRate).reduce((a, b) => a + b) /
              probed.length;
    final score = avg * 100;
    final combos = activeDeclared.values.fold<int>(
      0,
      (n, caps) => n + caps.length,
    );
    final coverageComplete = combos > 0 && probed.length >= combos;
    final grade = probed.isEmpty
        ? '● 暂无数据'
        : !coverageComplete
        ? '● 探测中'
        : score >= 80
        ? '● 运行良好'
        : score >= 60
        ? '● 基本可用'
        : '● 需关注';
    // [Luolin] 步3 导入引导：把「源不够用」变成可操作的自救出口，而不是只显示红字。
    final okCombos = health
        .where(
          (h) =>
              (h.totalOk + h.totalFail) > 0 &&
              !h.isOpen &&
              h.successRate >= 0.6,
        )
        .length;
    // [XY] v0.2.3：巡检未完成时不弹「当前可用音源不足」。
    // 旧逻辑拿「已探测的 3 个可用」比「声明的 29 个组合」，会把探测中的正常状态误报成短缺。
    final guidanceNeeded = LinSourceGuidance.needed(
      okCombos: okCombos,
      totalCombos: combos,
      probedEmpty: probed.isEmpty,
    );
    final needHelp = guidanceNeeded && (probed.isEmpty || coverageComplete);
    final guidance = needHelp
        ? _buildGuidanceCard(
            cs,
            okCombos: okCombos,
            totalCombos: combos,
            probedEmpty: probed.isEmpty,
          )
        : null;
    final metrics = LinMetrics.instance.snapshot();
    return [
      if (guidance != null) guidance,
      LinSectionHeader(
        title: '落雪源健康度',
        subtitle: '备用源池的可用性概览',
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
            IconButton(
              tooltip: '一键探测所有源与缓存',
              icon: Icon(
                _probingAll ? Icons.hourglass_top_rounded : Icons.radar_rounded,
                size: 20,
                color: cs.primary,
              ),
              onPressed: _probingAll ? null : _runProbeAll,
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: LinHealthGauge(
          score: score,
          label: '健康分',
          grade: grade,
          hasData: probed.isNotEmpty,
          complete: coverageComplete,
          online: activeIds.length,
          combos: combos,
          probed: probed.length,
          available: okCombos,
          playbackRate: metrics.isEmpty ? null : metrics.okRate,
          playbackSamples: metrics.sampleCount,
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: LinHealthStats(
          online: activeIds.length,
          combos: combos,
          circuits: health.where((h) => h.isOpen).length,
          candidates: pool.entryCount,
          hasData: probed.isNotEmpty,
        ),
      ),
      const LinSectionHeader(
        title: '音源健康度',
        subtitle: '按源聚合 · 含趋势',
      ),
      if (declared.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Center(
            child: Text(
              '暂无音源，导入后显示健康度',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
        ),
      ...declared.entries.map((e) {
        final scriptHealth = healthAll.where((h) => h.scriptId == e.key).toList();
        // 该源的趋势：取历史最长的一条（探测多次的源）
        final trend = scriptHealth.fold<List<double>>(
          <double>[],
          (acc, h) => h.rateHistory.length > acc.length
              ? List<double>.from(h.rateHistory)
              : acc,
        );
        final ps = scriptHealth
            .where((h) => h.totalOk + h.totalFail > 0)
            .toList();
        final srcRate = ps.isEmpty
            ? null
            : ps.map((h) => h.successRate).reduce((a, b) => a + b) / ps.length;
        final srcColor = srcRate == null
            ? cs.onSurfaceVariant
            : srcRate >= .8
            ? Colors.teal.shade700
            : srcRate >= .6
            ? Colors.amber.shade700
            : cs.error;
        final name = e.key
            .replaceFirst('builtin:', '')
            .replaceFirst('import:', '');
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: .55),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                    child: Center(
                      child: Text(
                        name.substring(0, 1).toUpperCase(),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: cs.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          e.value.keys
                              .map((k) => k.toUpperCase())
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    srcRate == null
                        ? '—'
                        : (srcRate * 100).round().toString() + '%',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: srcColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LinTrendSparkline(history: trend, color: srcColor),
              const SizedBox(height: 8),
              LinPlatformChips(
                declared: e.value.keys.toList(),
                health: {for (final h in scriptHealth) h.platform: h},
              ),
            ],
          ),
        );
      }),
      LinSectionHeader(
        title: '按歌曲划分的候选池',
        subtitle: pool.recordings.isEmpty
            ? '搜索或播放后生成跨源副本'
            : '${pool.recordingCount} 组 · ${pool.entryCount} 个候选副本',
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: LinSongCandidatePool(
          recordings: pool.recordings,
          candidatesFor: (id) =>
              CandidatePool.instance.candidatesOfRecording(id),
        ),
      ),
    ];
  }

  List<Widget> _buildGroup(
    LinTrust trust,
    ThemeData theme,
    ColorScheme colors,
  ) {
    final items = _entries.where((e) => e.trust == trust).toList();
    if (items.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Text(
            trust == LinTrust.builtin ? '没有内置音源。' : '还没有导入音源。点右上角 + 导入。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ];
    }
    return [
      for (final e in items)
        _SourceTile(
          entry: e,
          theme: theme,
          colors: colors,
          capText: _capText(e),
          healthText: _healthText(e),
          sizeText: _fmtSize(e.sizeBytes),
          canMoveUp: _entries.indexOf(e) > 0,
          canMoveDown: _entries.indexOf(e) < _entries.length - 1,
          onToggle: (v) => _toggle(e, v),
          onMoveUp: () => _move(e, -1),
          onMoveDown: () => _move(e, 1),
          onUpdate: () => unawaited(_update(e)),
          onRemove: () => unawaited(_remove(e)),
        ),
    ];
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.entry,
    required this.theme,
    required this.colors,
    required this.capText,
    required this.healthText,
    required this.sizeText,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggle,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onUpdate,
    required this.onRemove,
  });

  final _SourceEntry entry;
  final ThemeData theme;
  final ColorScheme colors;
  final String capText;
  final String healthText;
  final String sizeText;
  final bool canMoveUp;
  final bool canMoveDown;
  final ValueChanged<bool> onToggle;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onUpdate;
  final VoidCallback onRemove;

  /// 版本号显示：脚本里可能自带 "v" 前缀（如 v1.2.0），避免出现 "vv1.2.0"。
  static String _verLabel(String raw) {
    final t = raw.trim();
    return t.toLowerCase().startsWith('v') ? t : 'v' + t;
  }

  Widget _action(IconData icon, String tip, VoidCallback? onPressed) {
    return IconButton(
      tooltip: tip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      color: colors.onSurfaceVariant,
      disabledColor: colors.onSurfaceVariant.withValues(alpha: 0.3),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasError = entry.error != null;
    final trustLabel = entry.isBuiltin ? '内置' : '导入';
    final meta = <String>[
      if (entry.author != '-' && entry.author.isNotEmpty) entry.author,
      if (entry.version != '-') _verLabel(entry.version),
      sizeText,
    ].join(' · ');
    final healthColor = healthText.contains('熔断')
        ? colors.error
        : colors.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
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
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  entry.isBuiltin
                      ? Icons.cloud_outlined
                      : Icons.extension_outlined,
                  size: 20,
                  color: colors.onSecondaryContainer,
                ),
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
                            entry.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 15,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            trustLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 11,
                              color: colors.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          color: colors.onSurfaceVariant.withValues(
                            alpha: .85,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Switch(value: entry.enabled, onChanged: onToggle),
            ],
          ),
          if (capText.isNotEmpty ||
              healthText.isNotEmpty ||
              entry.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 52, right: 6, top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (capText.isNotEmpty)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            hasError
                                ? Icons.error_outline_rounded
                                : Icons.tune_rounded,
                            size: 14,
                            color: hasError
                                ? colors.error
                                : colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            capText,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                              height: 1.35,
                              color: hasError
                                  ? colors.error
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (healthText.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        healthText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          height: 1.35,
                          color: healthColor,
                        ),
                      ),
                    ),
                  if (entry.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        entry.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          height: 1.35,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 36, top: 2),
            child: Row(
              children: [
                const Spacer(),
                _action(
                  Icons.keyboard_arrow_up_rounded,
                  '上移（提高权重）',
                  canMoveUp ? onMoveUp : null,
                ),
                _action(
                  Icons.keyboard_arrow_down_rounded,
                  '下移（降低权重）',
                  canMoveDown ? onMoveDown : null,
                ),
                _action(
                  Icons.refresh_rounded,
                  '更新（重新加载脚本）',
                  onUpdate,
                ),
                _action(
                  Icons.delete_outline_rounded,
                  entry.isBuiltin ? '内置源不可删除' : '删除',
                  entry.isBuiltin ? null : onRemove,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
