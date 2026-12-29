#!/bin/bash
# CESC iOS 出包（Theos）：make package -> 组装 Payload -> CESCApp.ipa
set -e
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

APP_NAME="CESCApp"
IPA_NAME="CESCApp.ipa"

if [ -z "${THEOS:-}" ]; then
  export THEOS="$HOME/theos"
fi
echo "[build] THEOS=$THEOS ARCHS=${ARCHS:-arm64 arm64e}"

# 1) 资源检查（www 必须是现有 dist 全量）
if [ ! -f "Resources/www/index.html" ]; then
  echo "[build] Resources/www/index.html 缺失：先铺设 dist"
  exit 1
fi
echo "[build] www 文件数: $(find Resources/www -type f | wc -l | tr -d ' ')"
if ! grep -q "ow-hook-ios" Resources/www/index.html 2>/dev/null; then
  echo "[build] 提示：www/index.html 未引用 hook（iOS 侧由 WKUserScript 注入，可忽略）"
fi

make clean 2>/dev/null || true
: > build.log

# Theos vendor 自愈：缺 vendor/include 或 dm.pl 时先补齐，否则 package/stage 都会挂在 before-all
if [ ! -d "$THEOS/vendor/include" ] || [ ! -x "$THEOS/bin/dm.pl" ]; then
  if [ -x "$THEOS/bin/update-theos" ]; then
    echo "[build] provision theos vendor (update-theos)"
    ( cd "$THEOS" && ./bin/update-theos ) 2>&1 | tee -a build.log || true
  fi
fi

echo "[build] make package"
if make -j"$(sysctl -n hw.ncpu)" ARCHS="${ARCHS:-arm64 arm64e}" package 2>&1 | tee -a build.log; then
  echo "[build] package ok"
else
  echo "[build] package failed, falling back to stage"
  make -j"$(sysctl -n hw.ncpu)" ARCHS="${ARCHS:-arm64 arm64e}" stage 2>&1 | tee -a build.log || true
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
[ -f "$APP/www/index.html" ] && echo "[build] www in bundle: yes ($(find "$APP/www" -type f | wc -l | tr -d ' ') files)" \
  || { echo "[build] www 没进 bundle!"; exit 1; }

echo "[build] packaging ipa"
rm -rf .ipa
mkdir -p .ipa/Payload
cp -R "$APP" .ipa/Payload/
cd .ipa
zip -qry "../${IPA_NAME}" Payload
cd "$HERE"
ls -lh "${IPA_NAME}"
echo "[build] done: $HERE/${IPA_NAME}"