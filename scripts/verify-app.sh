#!/bin/bash
# Checks a built HeyMac.app: contents, signature, and that the models really load.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="${1:-$(dirname "$SCRIPT_DIR")/dist/HeyMac.app}"
fail() { echo "FAIL: $*" >&2; exit 1; }

[ -d "$APP" ] || fail "no app at $APP"
for path in \
    Contents/MacOS/HeyMac \
    Contents/Info.plist \
    Contents/Resources/HeyMac_HeyMacCore.bundle \
    Contents/Resources/en.lproj/Localizable.strings \
    Contents/Resources/en.lproj/Localizable.stringsdict \
    Contents/Resources/en.lproj/InfoPlist.strings \
    Contents/Resources/ru.lproj/Localizable.strings \
    Contents/Resources/ru.lproj/Localizable.stringsdict \
    Contents/Resources/ru.lproj/InfoPlist.strings \
    Contents/Resources/zh-Hans.lproj/Localizable.strings \
    Contents/Resources/zh-Hans.lproj/Localizable.stringsdict \
    Contents/Resources/zh-Hans.lproj/InfoPlist.strings \
    Contents/Resources/Animations/unlockstatic.png \
    Contents/Resources/Animations/unlockanimation.mp4 \
    Contents/Resources/Animations/unsuccessfulunlockanimation.mp4 \
    Contents/Resources/THIRD_PARTY_NOTICES.md \
    Contents/Frameworks/Sparkle.framework \
    Contents/Library/LaunchAgents/com.heymac.app.agent.plist
do
    [ -e "$APP/$path" ] || fail "missing $path"
done

for arch in arm64 x86_64; do
    lipo "$APP/Contents/MacOS/HeyMac" -verify_arch "$arch" || fail "executable has no $arch version"
done
codesign --verify --deep --strict "$APP" || fail "signature does not verify"
[ "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$APP/Contents/Info.plist")" = "true" ] || fail "LSUIElement is not set (the app would show a Dock icon)"
/usr/libexec/PlistBuddy -c 'Print :NSCameraUsageDescription' "$APP/Contents/Info.plist" >/dev/null || fail "no camera usage description"
/usr/libexec/PlistBuddy -c 'Print :CFBundleDevelopmentRegion' "$APP/Contents/Info.plist" | grep -qx en || fail "development region is not en"


"$APP/Contents/MacOS/HeyMac" --self-check || fail "self-check failed"

echo "OK: $APP"
