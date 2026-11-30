#!/bin/zsh
# 构建并打包 Reprise.app，然后启动
set -e -o pipefail
cd "$(dirname "$0")"
swift build -c release 2>&1 | grep -E 'error|warning: unre|Compiling|Build' | tail -20
BIN=$(swift build -c release --show-bin-path)
APP=build/Reprise.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Reprise" "$APP/Contents/MacOS/Reprise"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources/zh-Hans.lproj"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# 有自建的开发证书就用它（优先 "Reprise Dev"，兼容改名前的 "DeskFinger Dev"），这样系统权限在重新构建后不会丢；否则 ad-hoc
IDS=$(security find-identity -v -p codesigning 2>/dev/null)
IDENT=""
for c in "Reprise Dev" "DeskFinger Dev"; do
  if echo "$IDS" | grep -q "\"$c\""; then IDENT="$c"; break; fi
done
if [ -n "$IDENT" ]; then
  codesign --force --sign "$IDENT" "$APP" 2>/dev/null && echo "signed with $IDENT"
else
  codesign --force --sign - "$APP" 2>/dev/null && echo "signed ad-hoc"
fi
echo "built $APP"
if [ "$1" = "run" ]; then
  pkill -x Reprise 2>/dev/null || true
  sleep 0.3
  open "$APP"
fi
# ./build.sh install  →  装到 /Applications 并启动（日常就从这里启动，构建目录里的只是中间产物）
if [ "$1" = "install" ]; then
  pkill -x Reprise 2>/dev/null || true
  sleep 0.3
  rm -rf /Applications/Reprise.app
  cp -R "$APP" /Applications/Reprise.app
  echo "installed /Applications/Reprise.app"
  open /Applications/Reprise.app
fi
