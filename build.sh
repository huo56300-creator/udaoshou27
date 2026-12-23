#!/bin/bash
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

IDENT="${IDENT:-mha}"        # mha | wql
case "$IDENT" in
  wql) ENT="entitlements_wql.plist" ; ID="com.jqkj.app" ;;
  *)   ENT="entitlements.plist"     ; ID="com.apple.mobile.MobileHouseArrest" ;;
esac
echo "==> identity=$IDENT bundle=$ID entitlements=$ENT"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" Resources/Info.plist 2>/dev/null || true

[ -z "$THEOS" ] && export THEOS="$HOME/theos"
echo "    THEOS=$THEOS"

make clean 2>/dev/null || true

echo "==> make package（ldid 签名；失败则退回 stage）"
if ! make -j"$(sysctl -n hw.ncpu)" package 2>&1 | tee build.log; then
  echo "!! package 失败，尝试 make stage"
  make -j"$(sysctl -n hw.ncpu)" stage 2>&1 | tee -a build.log || true
fi

APP="$(ls -d .theos/_/Applications/WQLApp.app 2>/dev/null | head -1)"
if [ -z "$APP" ]; then
  echo "!! 未生成 .app（见 build.log 尾部）"
  tail -n 120 build.log || true
  exit 1
fi

echo "==> 打包 IPA（$APP）"
rm -rf .ipa && mkdir -p .ipa/Payload
cp -R "$APP" .ipa/Payload/
( cd .ipa && zip -qry ../WQLApp.ipa Payload )
ls -lh WQLApp.ipa
echo
echo "签名（如未在 CI 内签）： ldid -S$ENT Payload/WQLApp.app/WQLApp"
echo "或： codesign -f -s <identity> --entitlements $ENT Payload/WQLApp.app"