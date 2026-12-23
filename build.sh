#!/bin/bash
# Builds dist/Foliwren.app. Usage: ./build.sh [--test] [--open] [--install]
set -euo pipefail; cd "$(dirname "$0")"
swift build -c release
BIN=.build/release/Foliwren APP=dist/Foliwren.app
[[ " $* " == *" --test "* ]] && "$BIN" --selftest
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# macOS draws Liquid Glass only for apps stamped with a current SDK; SwiftPM stamps the deployment target.
xcrun vtool -set-build-version macos 14.0 "$(plutil -extract Version raw "$(ls -d "$(xcode-select -p)"/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk)/SDKSettings.plist")" -replace -output "$APP/Contents/MacOS/Foliwren" "$BIN"; cp Info.plist "$APP/Contents/"
if [ ! -f dist/AppIcon.icns ] || [ site/icon.svg -nt dist/AppIcon.icns ]; then
  swift tools/icon.swift dist/AppIcon.iconset && iconutil -c icns dist/AppIcon.iconset -o dist/AppIcon.icns; fi
cp dist/AppIcon.icns "$APP/Contents/Resources/"
# Quick Look: a small sandboxed extension, built straight from its one source file.
QL="$APP/Contents/PlugIns/FoliwrenQuickLook.appex/Contents"; mkdir -p "$QL/MacOS"; cp QuickLook/Info.plist "$QL/"
xcrun swiftc -O -parse-as-library -application-extension -target "$(uname -m)-apple-macos14.0" -module-name FoliwrenQuickLook QuickLook/Preview.swift \
  -framework QuickLookUI -Xlinker -e -Xlinker _NSExtensionMain -o "$QL/MacOS/FoliwrenQuickLook"
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
xattr -cr "$APP"; codesign --force --sign "${ID:--}" --entitlements QuickLook/sandbox.entitlements "${QL%/Contents}"; codesign --force --sign "${ID:--}" "$APP"
[[ " $* " == *" --install "* ]] && mkdir -p ~/Applications && rm -rf ~/Applications/Foliwren.app && cp -R "$APP" ~/Applications/ && APP=~/Applications/Foliwren.app
[[ " $* " == *" --open "* ]] && open "$APP"
echo "Built $APP"
