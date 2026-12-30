#!/bin/bash
# CESC iOS 出包（Theos）—— 工程结构与 wql-app-brand-uduoduo 保持一致：
#   IDENT=mha  → 伪装 MobileHouseArrest 身份（容器通道首选，默认）
#   IDENT=mha2 → 伪装 MobileHouseArrest2
#   IDENT=wql  → 宿主身份 com.cesc.exchange + AppGroup group.com.cesc.exchange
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
  # 与 uduoduo 出货包一致：Info.plist 里不放 WQLAppGroup（运行时从签名 entitlements 自动发现）
  echo "[build] 未传 GROUP：Info.plist 保持无 WQLAppGroup"
fi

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