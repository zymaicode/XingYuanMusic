import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// [XY] Rust 治理层 FFI 绑定
///
/// ## 设计
///
/// 参考 md3Music 已有的 `kugou_server` 做法（libkugou_server.so + dart:ffi），
/// 不用 flutter_rust_bridge，避免 codegen 步骤。
///
/// ## 生命周期
///
/// ```dart
/// final rust = XyRustGovernance.load();   // 加载 .so
/// if (rust != null) {
///   final chain = rust.qualityFallback('flac24bit');
/// }
/// ```
///
/// 加载失败返回 null，调用方回退到 Dart 实现（这是 kill switch 的运行时形态）。
class XyRustGovernance {
  XyRustGovernance._(this._lib);

  final DynamicLibrary _lib;

  // ---------- 函数签名 ----------

  late final _QfVersionC _qfVersion = _lib
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>('qf_version');

  late final _QfFreeStringC _qfFree = _lib.lookupFunction<
      Void Function(Pointer<Utf8>),
      void Function(Pointer<Utf8>)>('qf_free_string');

  late final _QfQualityFallbackC _qfQualityFallback = _lib.lookupFunction<
      Pointer<Utf8> Function(Pointer<Utf8>),
      Pointer<Utf8> Function(Pointer<Utf8>)>('qf_quality_fallback');

  late final _QfOrderPlatformsC _qfOrderPlatforms = _lib.lookupFunction<
      Pointer<Utf8> Function(Double, Double, Double, Double, Double),
      Pointer<Utf8> Function(double, double, double, double, double)>(
    'qf_order_platforms',
  );

  late final _QfNormalizedNameC _qfNormalizedName = _lib.lookupFunction<
      Pointer<Utf8> Function(Pointer<Utf8>),
      Pointer<Utf8> Function(Pointer<Utf8>)>('qf_normalized_name');

  late final _QfAcceptsC _qfAccepts = _lib.lookupFunction<
      Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int64, Pointer<Utf8>,
          Pointer<Utf8>, Int64),
      int Function(Pointer<Utf8>, Pointer<Utf8>, int, Pointer<Utf8>,
          Pointer<Utf8>, int)>('qf_accepts');

  late final _QfHealthScoreC _qfHealthScore = _lib.lookupFunction<
      Double Function(Int64, Int64, Int64, Int64, Int32, Int32, Int64),
      double Function(int, int, int, int, int, int, int)>('qf_health_score');

  // ---------- 加载 ----------

  /// 尝试加载 Rust 库。失败返回 null（调用方回退 Dart 实现）。
  static XyRustGovernance? load() {
    try {
      final lib = _open();
      if (lib == null) return null;
      final g = XyRustGovernance._(lib);
      // 探活：调一次版本函数确认符号可用
      final v = g.version;
      if (v.isEmpty) return null;
      return g;
    } catch (_) {
      return null;
    }
  }

  static DynamicLibrary? _open() {
    if (Platform.isAndroid) return DynamicLibrary.open('libxy_governance.so');
    if (Platform.isWindows) return DynamicLibrary.open('xy_governance.dll');
    if (Platform.isMacOS) return DynamicLibrary.open('libxy_governance.dylib');
    if (Platform.isLinux) return DynamicLibrary.open('libxy_governance.so');
    return null;
  }

  // ---------- 调用封装 ----------

  String get version {
    final p = _qfVersion();
    final s = p.toDartString();
    _qfFree(p);
    return s;
  }

  /// unit-001：音质降级链
  List<String> qualityFallback(String requested) {
    final req = requested.toNativeUtf8();
    try {
      final out = _qfQualityFallback(req);
      final s = out.toDartString();
      _qfFree(out);
      return s.split(',');
    } finally {
      malloc.free(req);
    }
  }

  /// unit-002：平台排序
  List<String> orderPlatforms({
    required double kg,
    required double kw,
    required double tx,
    required double wy,
    required double mg,
  }) {
    final out = _qfOrderPlatforms(kg, kw, tx, wy, mg);
    final s = out.toDartString();
    _qfFree(out);
    return s.split(',');
  }

  /// unit-003：归一化歌名
  String normalizedName(String name) {
    final n = name.toNativeUtf8();
    try {
      final out = _qfNormalizedName(n);
      final s = out.toDartString();
      _qfFree(out);
      return s;
    } finally {
      malloc.free(n);
    }
  }

  /// unit-004：同曲判定。dur 传 null 表示无时长。
  bool accepts({
    required String aName,
    required String aSinger,
    int? aDur,
    required String bName,
    required String bSinger,
    int? bDur,
  }) {
    final an = aName.toNativeUtf8();
    final asg = aSinger.toNativeUtf8();
    final bn = bName.toNativeUtf8();
    final bsg = bSinger.toNativeUtf8();
    try {
      return _qfAccepts(
            an, asg, aDur ?? -1, bn, bsg, bDur ?? -1,
          ) ==
          1;
    } finally {
      malloc.free(an);
      malloc.free(asg);
      malloc.free(bn);
      malloc.free(bsg);
    }
  }

  /// unit-005：健康度评分。lastFailMs 传 null 表示从未失败。
  double healthScore({
    required int ok,
    required int fail,
    required int avgLatencyMs,
    int? lastFailMs,
    required bool isPoisoned,
    required bool isCooling,
    required int nowMs,
  }) {
    return _qfHealthScore(
      ok,
      fail,
      avgLatencyMs,
      lastFailMs ?? -1,
      isPoisoned ? 1 : 0,
      isCooling ? 1 : 0,
      nowMs,
    );
  }
}

// ---------- C 函数类型 ----------

typedef _QfVersionC = Pointer<Utf8> Function();
typedef _QfQualityFallbackC = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _QfOrderPlatformsC = Pointer<Utf8> Function(
    Double, Double, Double, Double, Double);
typedef _QfNormalizedNameC = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _QfAcceptsC = Int32 Function(
    Pointer<Utf8>, Pointer<Utf8>, Int64, Pointer<Utf8>, Pointer<Utf8>, Int64);
typedef _QfHealthScoreC = Double Function(
    Int64, Int64, Int64, Int64, Int32, Int32, Int64);
