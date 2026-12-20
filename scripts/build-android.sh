#!/usr/bin/env bash
# 交叉编译 Rust 协议核心到 Android，产物直接放进 Flutter 的 jniLibs。
#
#   scripts/build-android.sh                 # 默认 arm64-v8a
#   ABIS="arm64-v8a armeabi-v7a" scripts/build-android.sh
#
# 注意：Android 上不能用 hidapi（需要 libusb / root），所以关闭默认的 hid 特性，
# 设备读写由 Kotlin 侧 UsbManager 通过「推送式传输」完成。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$HOME/Library/Android/sdk/ndk/30.0.16248370}"
ABIS="${ABIS:-arm64-v8a}"
OUT="$ROOT/apps/flutter/android/app/src/main/jniLibs"

if [[ ! -d "$ANDROID_NDK_HOME" ]]; then
  echo "找不到 NDK：${ANDROID_NDK_HOME}（可用 ANDROID_NDK_HOME 指定）" >&2
  exit 1
fi

cd "$ROOT"
echo "==> 交叉编译 mipb-ffi（${ABIS}）→ ${OUT}"
# shellcheck disable=SC2086
cargo ndk -t $ABIS -o "$OUT" build --release -p mipb-ffi --no-default-features

echo "==> 产物"
find "$OUT" -name 'libmipb_ffi.so' -exec ls -la {} \;
