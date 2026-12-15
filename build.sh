#!/bin/bash
set -eu
cd "$(dirname "$0")"
bundle="${1:-build/Wiz.app}"
mkdir -p "$bundle/Contents/MacOS"
swiftc -O -target arm64-apple-macos26 *.swift -o "$bundle/Contents/MacOS/Wiz"
cp Info.plist "$bundle/Contents/"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
