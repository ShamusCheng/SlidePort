#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo '找不到 Xcode。此專案需要 macOS 與完整 Xcode。' >&2
  exit 1
fi
xcodebuild -version
test -s litehook/src/litehook.c
work="$(mktemp -d "${TMPDIR:-/tmp}/slideport.XXXXXX")"
trap 'rm -rf "$work"' EXIT
xcodebuild archive -archivePath "$work/SP.xcarchive" -scheme LiveContainer -project LiveContainer.xcodeproj -sdk iphoneos -arch arm64 -configuration Release
mkdir -p "$work/Payload"
app="$work/Payload/LiveContainer.app"
ditto "$work/SP.xcarchive/Products/Applications/LiveContainer.app" "$app"
# Match upstream standalone packaging. Keep the multitasking extension.
if [ -d "$app/Frameworks/SideStoreSupport.framework" ]; then
  mv "$app/Frameworks/SideStoreSupport.framework" "$work/"
fi
test -x "$app/LiveContainer"
test -x "$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI"
test -x "$app/PlugIns/LiveProcess.appex/LiveProcess"
for f in "$app/LiveContainer" "$app/Frameworks/LiveContainerSwiftUI.framework/LiveContainerSwiftUI" "$app/PlugIns/LiveProcess.appex/LiveProcess"; do
  xcrun lipo "$f" -verify_arch arm64
done
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" = "tw.slideport.host"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/PlugIns/LiveProcess.appex/Info.plist")" = "tw.slideport.host.LiveProcess"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes:0:CFBundleURLSchemes:1' "$app/Info.plist")" = "slideport"
(cd "$work" && /usr/bin/zip -qry SlidePort.ipa Payload -x '*/.DS_Store' '*/._*' && unzip -tq SlidePort.ipa)
mv "$work/SlidePort.ipa" ./SlidePort.ipa
echo "已打包 $PWD/SlidePort.ipa，安裝時仍需簽署並保留 LiveProcess。"
