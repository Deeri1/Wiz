#!/bin/bash
set -eu
cd "$(dirname "$0")"
bundle="${1:-build/Wiz.app}"
resources="$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/MacOS" "$resources" build/Wiz.iconset
swiftc -O -target arm64-apple-macos26 *.swift -o "$bundle/Contents/MacOS/Wiz"
swift tools/Icon.swift build/Wiz.iconset
iconutil -c icns build/Wiz.iconset -o "$resources/Wiz.icns"
cp Subtitles-LICENSE "$resources/"
ditto Resources "$resources"
cp Info.plist "$bundle/Contents/"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
