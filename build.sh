#!/bin/bash
set -e
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

IDENT="${IDENT:-mha}"
if [ "$IDENT" = "mha2" ]; then
  ENT="entitlements_mha2.plist"
  BUNDLE_ID="com.apple.mobile.MobileHouseArrest2"
elif [ "$IDENT" = "wql" ]; then
  ENT="entitlements_wql.plist"
  BUNDLE_ID="com.jqkj.app"
else
  ENT="entitlements.plist"
  BUNDLE_ID="com.apple.mobile.MobileHouseArrest"
fi

echo "[build] identity=$IDENT bundle=$BUNDLE_ID entitlements=$ENT"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" Resources/Info.plist 2>/dev/null || true

if [ -z "${THEOS:-}" ]; then
  export THEOS="$HOME/theos"
fi
echo "[build] THEOS=$THEOS ARCHS=${ARCHS:-arm64e arm64}"

make clean 2>/dev/null || true
: > build.log

echo "[build] make package"
if make -j"$(sysctl -n hw.ncpu)" ARCHS="${ARCHS:-arm64e arm64}" package 2>&1 | tee -a build.log; then
  echo "[build] package ok"
else
  echo "[build] package failed, falling back to stage"
  make -j"$(sysctl -n hw.ncpu)" ARCHS="${ARCHS:-arm64e arm64}" stage 2>&1 | tee -a build.log || true
fi

APP="$(ls -d .theos/_/Applications/OPENsrc.app 2>/dev/null | head -1)"
if [ -z "$APP" ]; then
  APP="$(find .theos -maxdepth 4 -type d -name 'OPENsrc.app' 2>/dev/null | head -1)"
fi
if [ -z "$APP" ]; then
  echo "[build] no .app produced, tail of build.log:"
  tail -n 150 build.log || true
  exit 1
fi

echo "[build] packaging ipa from $APP"
rm -rf .ipa
mkdir -p .ipa/Payload
cp -R "$APP" .ipa/Payload/
cd .ipa
zip -qry ../OPENsrc.ipa Payload
cd "$HERE"
ls -lh OPENsrc.ipa
echo "[build] done: $HERE/OPENsrc.ipa"
