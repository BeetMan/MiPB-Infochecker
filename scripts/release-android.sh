#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '/^version:/ {split($2,v,"+");print v[1]}' apps/flutter/pubspec.yaml)
if [[ ! -f apps/flutter/android/key.properties ]]; then
  echo '请先按 docs/release.md 配置 Android 发布密钥。' >&2
  exit 1
fi
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
signer=$(find "$sdk/build-tools" -name apksigner -type f | sort | tail -1)
ABIS=arm64-v8a scripts/build-android.sh
(cd apps/flutter && flutter build apk --release --target-platform android-arm64 --split-per-abi)
apk=apps/flutter/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
"$signer" verify "$apk"
unzip -tq "$apk" lib/arm64-v8a/libmipb_ffi.so
mkdir -p dist
out="dist/MiPB-InfoChecker-$version-Android-arm64.apk"
cp "$apk" "$out"
echo "$out"
