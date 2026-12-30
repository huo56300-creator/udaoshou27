#!/bin/bash
# CESC iOS 鍑哄寘锛圱heos锛夆€斺€?宸ョ▼缁撴瀯涓?wql-app-brand-uduoduo 淇濇寔涓€鑷达細
#   IDENT=mha  鈫?浼 MobileHouseArrest 韬唤锛堝鍣ㄩ€氶亾棣栭€夛紝榛樿锛?#   IDENT=mha2 鈫?浼 MobileHouseArrest2
#   IDENT=wql  鈫?瀹夸富韬唤 com.cesc.exchange + AppGroup group.com.cesc.exchange
set -e
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

APP_NAME="CESCApp"
IPA_NAME="CESCApp.ipa"
IDENT="${IDENT:-mha}"

if [ "$IDENT" = "mha2" ]; then
  ENT="entitlements_mha2.plist"
  BUNDLE_ID="com.apple.mobile.MobileHouseArrest2"
elif [ "$IDENT" = "wql" ]; then
  ENT="entitlements_wql.plist"
  BUNDLE_ID="com.cesc.exchange"
else
  ENT="entitlements.plist"
  BUNDLE_ID="com.apple.mobile.MobileHouseArrest"
fi

echo "[build] identity=$IDENT bundle=$BUNDLE_ID entitlements=$ENT"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" Resources/Info.plist 2>/dev/null || true

GROUP="${GROUP:-}"
if [ -n "$GROUP" ]; then
  echo "[build] App Group = $GROUP"
  /usr/libexec/PlistBuddy -c "Set :WQLAppGroup $GROUP" Resources/Info.plist 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :WQLAppGroup string $GROUP" Resources/Info.plist
else
  # 涓?uduoduo 鍑鸿揣鍖呬竴鑷达細Info.plist 閲屼笉鏀?WQLAppGroup锛堣繍琛屾椂浠庣鍚?entitlements 鑷姩鍙戠幇锛?  echo "[build] 鏈紶 GROUP锛欼nfo.plist 淇濇寔鏃?WQLAppGroup"
fi

if [ -z "${THEOS:-}" ]; then
  export THEOS="$HOME/theos"
fi
echo "[build] THEOS=$THEOS ARCHS=${ARCHS:-arm64e arm64}"

make clean 2>/dev/null || true
: > build.log

echo "[build] make package"
if make -j"$(sysctl -n hw.ncpu)" ARCHS="${ARCHS:-arm64}" package 2>&1 | tee -a build.log; then
  echo "[build] package ok"
else
  echo "[build] package failed, falling back to stage"
  make -j"$(sysctl -n hw.ncpu)" ARCHS="${ARCHS:-arm64}" stage 2>&1 | tee -a build.log || true
fi

APP="$(ls -d .theos/_/Applications/${APP_NAME}.app 2>/dev/null | head -1)"
if [ -z "$APP" ]; then
  APP="$(find .theos -maxdepth 4 -type d -name "${APP_NAME}.app" 2>/dev/null | head -1)"
fi
if [ -z "$APP" ]; then
  echo "[build] no .app produced, tail of build.log:"
  tail -n 200 build.log || true
  exit 1
fi

echo "[build] app = $APP"
ls -lh "$APP/${APP_NAME}" || true

echo "[build] packaging ipa"
rm -rf .ipa
mkdir -p .ipa/Payload
cp -R "$APP" .ipa/Payload/
cd .ipa
zip -qry "../${IPA_NAME}" Payload
cd "$HERE"
ls -lh "${IPA_NAME}"
echo "[build] done: $HERE/${IPA_NAME}"