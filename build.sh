#!/bin/bash
set -e
set -o pipefail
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

: > build.log
echo "==> make package"
if make -j"$(sysctl -n hw.ncpu)" package 2>&1 | tee -a build.log; then
  echo "    package OK"
else
  echo "!! package 澶辫触锛堝彲鑳界己 dm.pl锛夛紝閫€鍥?make stage"
  make -j"$(sysctl -n hw.ncpu)" stage 2>&1 | tee -a build.log || true
fi

APP="$(ls -d .theos/_/Applications/WQLApp.app 2>/dev/null | head -1)"
if [ -z "$APP" ]; then
  APP="$(find .theos -maxdepth 4 -name 'WQLApp.app' -type d 2>/dev/null | head -1)"
fi
if [ -z "$APP" ]; then
  echo "!! 鏈敓鎴?.app锛宐uild.log 灏鹃儴锛?
  tail -n 150 build.log || true
  exit 1
fi

echo "==> 鎵撳寘 IPA锛?APP锛?
rm -rf .ipa && mkdir -p .ipa/Payload
cp -R "$APP" .ipa/Payload/
( cd .ipa && zip -qry ../WQLApp.ipa Payload )
ls -lh WQLApp.ipa
echo
echo "绛惧悕锛圕I 鍐呭凡鐢?theos 鐢?$ENT 澶勭悊锛涙墜宸ユ椂锛夛細 ldid -S$ENT Payload/WQLApp.app/WQLApp"