//! 纯 C FFI 导出面
//!
//! 参考 md3Music 已有的 `kugou_server`（libkugou_server.so）做法：
//! 用 `#[no_mangle] pub extern "C"` 导出，Dart 侧用 `dart:ffi` 直接调用。
//!
//! 为什么不用 flutter_rust_bridge：
//!   1. 项目已有 dart:ffi 桥接先例，保持一致
//!   2. FRB 需要 codegen 步骤，增加构建复杂度
//!   3. 我们的接口都是简单类型（i64/f64/bool），无需复杂序列化
//!
//! ## 字符串返回约定
//!
//! 返回 `*mut c_char` 的函数，调用方**必须**调 `qf_free_string` 释放。

use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_double, c_int, c_longlong};

use crate::units::{candidate, health_score, platform_order, quality_fallback};

// ---------- 内存管理 ----------

/// 释放由本库分配的字符串。
///
/// # Safety
/// `ptr` 必须来自本库的某个返回 `*mut c_char` 的函数，且只能释放一次。
#[no_mangle]
pub unsafe extern "C" fn qf_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s).unwrap_or_default().into_raw()
}

// ---------- unit-001：音质降级 ----------

/// 给定请求音质，返回降级链（逗号分隔）。
///
/// # Safety
/// `requested` 必须是合法的 NUL 结尾 UTF-8 字符串。
/// 返回的指针需用 `qf_free_string` 释放。
#[no_mangle]
pub unsafe extern "C" fn qf_quality_fallback(requested: *const c_char) -> *mut c_char {
    if requested.is_null() {
        return to_c_string("128k".to_string());
    }
    let s = CStr::from_ptr(requested).to_string_lossy().to_string();
    let chain = quality_fallback::quality_fallback(&s);
    to_c_string(chain.join(","))
}

// ---------- unit-002：平台排序 ----------

/// 按 5 个分数排序平台，返回逗号分隔的平台序列（如 "kg,tx,kw,wy,mg"）。
#[no_mangle]
pub extern "C" fn qf_order_platforms(
    kg: c_double,
    kw: c_double,
    tx: c_double,
    wy: c_double,
    mg: c_double,
) -> *mut c_char {
    let mut m: std::collections::HashMap<&str, f64> = std::collections::HashMap::new();
    m.insert("kg", kg);
    m.insert("kw", kw);
    m.insert("tx", tx);
    m.insert("wy", wy);
    m.insert("mg", mg);
    let r = platform_order::order_by_health(|p| *m.get(p).unwrap_or(&0.0));
    to_c_string(r.join(","))
}

// ---------- unit-003：归一化 ----------

/// 归一化歌名。
///
/// # Safety
/// `name` 必须是合法的 NUL 结尾 UTF-8 字符串。
#[no_mangle]
pub unsafe extern "C" fn qf_normalized_name(name: *const c_char) -> *mut c_char {
    if name.is_null() {
        return to_c_string(String::new());
    }
    let s = CStr::from_ptr(name).to_string_lossy().to_string();
    to_c_string(candidate::normalized_name(&s))
}

// ---------- unit-004：同曲判定 ----------

/// 同曲判定。`a_dur`/`b_dur` 传 -1 表示无时长。
///
/// # Safety
/// 两个字符串指针必须合法 NUL 结尾 UTF-8。
#[no_mangle]
pub unsafe extern "C" fn qf_accepts(
    a_name: *const c_char,
    a_singer: *const c_char,
    a_dur: c_longlong,
    b_name: *const c_char,
    b_singer: *const c_char,
    b_dur: c_longlong,
) -> c_int {
    let an = if a_name.is_null() { String::new() } else { CStr::from_ptr(a_name).to_string_lossy().to_string() };
    let asg = if a_singer.is_null() { String::new() } else { CStr::from_ptr(a_singer).to_string_lossy().to_string() };
    let bn = if b_name.is_null() { String::new() } else { CStr::from_ptr(b_name).to_string_lossy().to_string() };
    let bsg = if b_singer.is_null() { String::new() } else { CStr::from_ptr(b_singer).to_string_lossy().to_string() };
    let ad = if a_dur < 0 { None } else { Some(a_dur) };
    let bd = if b_dur < 0 { None } else { Some(b_dur) };
    if candidate::accepts(&an, &asg, ad, &bn, &bsg, bd) { 1 } else { 0 }
}

// ---------- unit-005：健康度评分 ----------

/// 健康度评分。
///
/// `last_fail_ms` 传 -1 表示从未失败。
/// `now_ms` 由 Dart 传入（保证与 Dart 侧时间一致）。
#[no_mangle]
pub extern "C" fn qf_health_score(
    ok: c_longlong,
    fail: c_longlong,
    avg_latency_ms: c_longlong,
    last_fail_ms: c_longlong,
    is_poisoned: c_int,
    is_cooling: c_int,
    now_ms: c_longlong,
) -> c_double {
    let snap = health_score::CellSnapshot {
        ok,
        fail,
        avg_latency_ms,
        last_fail_ms: if last_fail_ms < 0 { None } else { Some(last_fail_ms) },
    };
    health_score::health_score(Some(&snap), is_poisoned != 0, is_cooling != 0, now_ms)
}

// ---------- 版本信息（用于确认库加载成功） ----------

/// 返回库版本字符串。
#[no_mangle]
pub extern "C" fn qf_version() -> *mut c_char {
    to_c_string(env!("CARGO_PKG_VERSION").to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    unsafe fn take(p: *mut c_char) -> String {
        let s = CStr::from_ptr(p).to_string_lossy().to_string();
        qf_free_string(p);
        s
    }

    fn cstr(s: &str) -> CString {
        CString::new(s).unwrap()
    }

    #[test]
    fn version_works() {
        unsafe {
            let v = take(qf_version());
            assert!(!v.is_empty());
        }
    }

    #[test]
    fn quality_fallback_ffi() {
        unsafe {
            let c = cstr("flac24bit");
            assert_eq!(take(qf_quality_fallback(c.as_ptr())), "flac24bit,flac,320k,128k");
            let c2 = cstr("unknown");
            assert_eq!(take(qf_quality_fallback(c2.as_ptr())), "128k");
        }
    }

    #[test]
    fn order_platforms_ffi() {
        unsafe {
            assert_eq!(take(qf_order_platforms(0.9, 0.5, 0.7, 0.3, 0.1)), "kg,tx,kw,wy,mg");
            assert_eq!(take(qf_order_platforms(0.5, 0.5, 0.5, 0.5, 0.5)), "kg,kw,tx,wy,mg");
        }
    }

    #[test]
    fn normalized_name_ffi() {
        unsafe {
            let c = cstr("晴天 (Live)");
            assert_eq!(take(qf_normalized_name(c.as_ptr())), "晴天");
        }
    }

    #[test]
    fn accepts_ffi() {
        unsafe {
            let an = cstr("晴天"); let asg = cstr("周杰伦");
            let bn = cstr("晴天"); let bsg = cstr("周杰伦");
            assert_eq!(qf_accepts(an.as_ptr(), asg.as_ptr(), 269, bn.as_ptr(), bsg.as_ptr(), 270), 1);
            assert_eq!(qf_accepts(an.as_ptr(), asg.as_ptr(), 269, bn.as_ptr(), bsg.as_ptr(), 272), 0);
        }
    }

    #[test]
    fn health_score_ffi() {
        const NOW: i64 = 1_000_000_000_000;
        // perfect: 0.7*1.0 + 0.3*1.0 = 1.0
        assert!((qf_health_score(10, 0, 500, -1, 0, 0, NOW) - 1.0).abs() < 1e-9);
        // partial: 0.7*0.7 + 0.3*0.5 = 0.64
        assert!((qf_health_score(7, 3, 5500, -1, 0, 0, NOW) - 0.64).abs() < 1e-9);
        // poisoned
        assert_eq!(qf_health_score(48, 3, 1500, -1, 1, 0, NOW), 0.0);
    }
}
