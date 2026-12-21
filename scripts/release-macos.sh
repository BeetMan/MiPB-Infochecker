#!/usr/bin/env bash
# 默认使用 Developer ID。仅在本地验证时传入 --local。
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
version=$(awk '/^version:/ {split($2,v,"+");print v[1]}' apps/flutter/pubspec.yaml)
name="MiPB InfoChecker"
file="MiPB-InfoChecker-$version-macOS-universal"
if [[ ${1:-} == --local ]]; then
  identity=-
  file="$file-local"
  sign=(--timestamp=none)
else
  identity=${MIPB_MAC_IDENTITY:?请指定 Developer ID Application 证书}
  sign=(--timestamp --options runtime)
fi
cargo build --locked -p mipb-ffi --release --target aarch64-apple-darwin --target x86_64-apple-darwin
(cd apps/flutter && flutter build macos --release)
mkdir -p dist
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
app="$tmp/stage/$name.app"
mkdir "$tmp/stage"
ditto --noextattr "apps/flutter/build/macos/Build/Products/Release/$name.app" "$app"
frameworks="$app/Contents/Frameworks"
lib="$frameworks/libmipb_ffi.dylib"
lipo -create target/{aarch64,x86_64}-apple-darwin/release/libmipb_ffi.dylib -output "$lib"
install_name_tool -id @rpath/libmipb_ffi.dylib "$lib"
check_universal() {
  local archs
  archs=$(lipo -archs "$1")
  if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
    echo "$1 不包含完整的通用架构：$archs" >&2
    exit 1
  fi
}
check_universal "$app/Contents/MacOS/$name"
for item in "$frameworks"/*.framework "$frameworks"/*.dylib; do
  [[ -e "$item" ]] || continue
  binary="$item"
  if [[ -d "$item" ]]; then binary="$item/$(basename "$item" .framework)"; fi
  check_universal "$binary"
  codesign --force --sign "$identity" "${sign[@]}" "$item"
done
codesign --force --sign "$identity" "${sign[@]}" --entitlements apps/flutter/macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"
ln -s /Applications "$tmp/stage/Applications"
dmg="$tmp/$file.dmg"
hdiutil create -volname "$name $version" -srcfolder "$tmp/stage" -fs HFS+ -format UDZO "$dmg"
if [[ $identity != - ]]; then
  codesign --sign "$identity" --timestamp "$dmg"
  if [[ -n ${MIPB_NOTARY_PROFILE:-} ]]; then
    xcrun notarytool submit "$dmg" --keychain-profile "$MIPB_NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
  else
    echo 'DMG 已签名，尚未公证。'
  fi
fi
mv "$dmg" "$root/dist/"
echo "$root/dist/$file.dmg"
