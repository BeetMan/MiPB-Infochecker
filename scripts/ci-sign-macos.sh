#!/usr/bin/env bash
set -euo pipefail
: "${RUNNER_TEMP:?Run on GitHub Actions}"
umask 077
keychain="$RUNNER_TEMP/mipb.keychain-db"
p12="$RUNNER_TEMP/mipb.p12"
password=$(openssl rand -hex 24)
security create-keychain -p "$password" "$keychain"
trap 'rm -f "$p12"; security delete-keychain "$keychain"' EXIT
security unlock-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
printf '%s' "${MACOS_P12_BASE64:?}" | base64 -D > "$p12"
security import "$p12" -k "$keychain" -P "${MACOS_P12_PASSWORD:?}" -T /usr/bin/codesign
rm -f "$p12"
unset MACOS_P12_BASE64 MACOS_P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
MIPB_MAC_IDENTITY=$(security find-identity -v -p codesigning "$keychain" | awk -F'"' '/Developer ID Application:/ {print $2}')
export MIPB_MAC_IDENTITY
umask 022
scripts/release-macos.sh

image="dist/MiPB-InfoChecker-$VERSION-macOS-universal.dmg"
codesign --verify --strict "$image"
mount="$RUNNER_TEMP/volume"
mkdir "$mount"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$image"
(
  trap 'hdiutil detach "$mount"' EXIT
  app="$mount/MiPB InfoChecker.app"
  codesign --verify --deep --strict "$app"
  cd apps/flutter
  MIPB_LIB_DIR="$app/Contents/Frameworks" dart run tool/selfcheck.dart
)
