#!/usr/bin/env bash
#
# 一键交叉编译 libxy_governance.so（4 个 Android ABI）
# 参考 md3Music 已有的 kugou_api_server/build_android.sh
#
# 关键：
#   Cargo.toml 必须 strip = false（否则 #[no_mangle] 符号被剥离）
#   编译后用 llvm-strip --strip-debug（不是 --strip-unneeded）
#   -> 保留动态符号表，只去调试信息，体积 4457KB -> 493KB
#
# 用法：
#   ./build_android.sh              # 编译 4 ABI 并复制到 jniLibs
#   ./build_android.sh --copy-only  # 只复制已有产物

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUST_DIR="$SCRIPT_DIR/rust"

# NDK 查找
NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [ -z "$NDK" ]; then
  for cand in "$HOME/Android/Sdk/ndk" "/e/AndroidSDK/ndk" "/c/Users/$USER/AppData/Local/Android/Sdk/ndk"; do
    if [ -d "$cand" ]; then
      NDK="$cand/$(ls -1 "$cand" | sort -V | tail -1)"
      break
    fi
  done
fi
echo "NDK: $NDK"

STRIP="$NDK/toolchains/llvm/prebuilt/windows-x86_64/bin/llvm-strip.exe"
[ -f "$STRIP" ] || STRIP="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"

export ANDROID_NDK_HOME="$NDK"
export ANDROID_NDK_ROOT="$NDK"

ABIS=(arm64-v8a armeabi-v7a x86 x86_64)
TARGETS=(aarch64-linux-android armv7-linux-androideabi i686-linux-android x86_64-linux-android)

cd "$RUST_DIR"

if [ "${1:-}" != "--copy-only" ]; then
  for i in "${!ABIS[@]}"; do
    abi="${ABIS[$i]}"
    echo "=== 编译 $abi ==="
    cargo ndk -t "$abi" build --release

    so="$RUST_DIR/target/${TARGETS[$i]}/release/libxy_governance.so"
    if [ -f "$so" ] && [ -x "$STRIP" ]; then
      "$STRIP" --strip-debug "$so"
      echo "  stripped: $(du -h "$so" | cut -f1)"
    fi
  done
fi

OUT="${2:-$SCRIPT_DIR/../../../open-source/md3Music/android/app/src/main/jniLibs}"
echo "=== 复制到 $OUT ==="
for i in "${!ABIS[@]}"; do
  abi="${ABIS[$i]}"
  so="$RUST_DIR/target/${TARGETS[$i]}/release/libxy_governance.so"
  if [ -f "$so" ]; then
    mkdir -p "$OUT/$abi"
    cp "$so" "$OUT/$abi/"
    echo "  $abi/libxy_governance.so"
  fi
done

echo "完成"
