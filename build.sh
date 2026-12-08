#!/bin/bash
# 构建原生 Mac 应用：build/声光疗愈.app
set -euo pipefail
cd "$(dirname "$0")"
APP="build/声光疗愈.app"

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Healing "$APP/Contents/MacOS/Healing"

if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make_icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# 音乐素材（由 music/make_music.py 生成）
if [ -f Music/tracks.json ]; then cp -R Music "$APP/Contents/Resources/Music"; rm -rf "$APP/Contents/Resources/Music/make_music.py" "$APP/Contents/Resources/Music/.work"; else echo "提示：没有 Music/，应用将没有音乐"; fi

# 语言表
mkdir -p "$APP/Contents/Resources/Lang"; cp Lang/*.json "$APP/Contents/Resources/Lang/" 2>/dev/null || true; rm -f "$APP/Contents/Resources/Lang/keys.json"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>声光疗愈</string>
  <key>CFBundleDisplayName</key><string>声光疗愈</string>
  <key>CFBundleIdentifier</key><string>local.healing.soundlight</string>
  <key>CFBundleExecutable</key><string>Healing</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.healthcare-fitness</string>
</dict>
</plist>
PLIST

# 内置合成器引擎：a-music 的 agb（优先用为本应用扩展过的那一份）
for AGB in "$HOME/Dev/a-music-healing-engine/target/release/agb" "$HOME/Dev/a-music/target/release/agb"; do
  if [ -x "$AGB" ]; then cp "$AGB" "$APP/Contents/Resources/agb"; codesign --force --sign - "$APP/Contents/Resources/agb"; echo "引擎：$AGB"; break; fi
done
codesign --force --sign - "$APP"
echo "完成：$APP"
