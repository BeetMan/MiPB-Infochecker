#!/usr/bin/env bash
set -euo pipefail
: "${RUNNER_TEMP:?Run on GitHub Actions}"
umask 077
store="$RUNNER_TEMP/mipb-release.p12"
properties=apps/flutter/android/key.properties
[[ ! -e "$properties" && ! -L "$properties" ]] || exit 1
trap 'rm -f "$store" "$properties"' EXIT
printf '%s' "${ANDROID_KEYSTORE_BASE64:?}" | base64 --decode > "$store"
cat >"$properties" <<PROPERTIES
storeFile=$store
storePassword=${ANDROID_KEYSTORE_PASSWORD:?}
keyAlias=mipb
keyPassword=$ANDROID_KEYSTORE_PASSWORD
PROPERTIES
unset ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/30.0.16248370"
umask 022
scripts/release-android.sh
apk="dist/MiPB-InfoChecker-$VERSION-Android-arm64.apk"
"$ANDROID_HOME/build-tools/37.0.0/aapt" dump badging "$apk" > "$RUNNER_TEMP/badging"
grep -Fx "application-label:'MiPB InfoChecker'" "$RUNNER_TEMP/badging"
grep -F "package: name='net.mieco.mipb_infochecker'" "$RUNNER_TEMP/badging" | grep -F "versionName='$VERSION'"
