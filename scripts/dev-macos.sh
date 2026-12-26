#!/usr/bin/env bash
# 一键：构建 Rust FFI → 构建 Flutter macOS → 启动 App（或跑自测截图）
#
#   scripts/dev-macos.sh              启动 GUI
#   scripts/dev-macos.sh --selftest   自动连真机、截取四个桌面页签到 /tmp 后退出
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> 构建 Rust 协议核心（release）"
cargo build --release -p mipb-ffi

echo "==> 构建 Flutter macOS（debug）"
cd "$ROOT/apps/flutter"
flutter build macos --debug

APP="./build/macos/Build/Products/Debug/MiPB InfoChecker.app/Contents/MacOS/MiPB InfoChecker"

if [[ "${1:-}" == "--selftest" ]]; then
  OUT="${MIPB_SELFTEST_OUT:-/tmp/mipb-flutter.png}"
  echo "==> 自测：自动连接真机并截图到 $OUT"
  MIPB_SELFTEST_OUT="$OUT" "$APP"
  ls -la "${OUT%.png}"*.png
else
  echo "==> 启动 $APP"
  exec "$APP"
fi
