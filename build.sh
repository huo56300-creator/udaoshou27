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
sed -i '' "s|WQLApp_CODESIGN_FLAGS = -S.*|WQLApp_CODESIGN_FLAGS = -S$(CURDIR)/$ENT|" Makefile 2>/dev/null || true

[ -z "$THEOS" ] && export THEOS="$HOME/theos"
echo "    THEOS=$THEOS"
make clean 2>/dev/null || true
make -j"$(sysctl -n hw.ncpu)" package
make ipa
ls -lh WQLApp.ipa
echo
echo "签名： ldid -S$ENT Payload/WQLApp.app/WQLApp   （或 codesign -f -s <id> --entitlements $ENT）"
