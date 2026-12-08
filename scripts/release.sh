#!/bin/bash
# 打发布包：构建 → 用 Developer ID 签名（开启强化运行时）→ 做成 dmg → 可选公证。
# 用法：SIGN_ID="Developer ID Application: 名字 (团队号)" [NOTARY_PROFILE=钥匙串里的公证配置名] scripts/release.sh 1.0
set -euo pipefail
cd "$(dirname "$0")/.."
VER="${1:?版本号}"; APP="build/声光疗愈.app"; DMG="dist/SoundLightHealing-$VER.dmg"
./build.sh
codesign --force --options runtime --timestamp -s "$SIGN_ID" "$APP/Contents/Resources/agb"
codesign --force --options runtime --timestamp -s "$SIGN_ID" "$APP"
codesign --verify --deep --strict "$APP"
STAGE="$(mktemp -d)"; ditto "$APP" "$STAGE/声光疗愈.app"; ln -s /Applications "$STAGE/Applications"
mkdir -p dist; hdiutil create -volname "Sound Light Healing" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
codesign --force --timestamp -s "$SIGN_ID" "$DMG"
rm -rf "$STAGE"
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
fi
echo "完成：$DMG"
