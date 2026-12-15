#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="Wiz-$version-arm64.dmg"
mkdir -p build
stage=$(mktemp -d "$PWD/build/staging.XXXXXX")
trap 'rm -rf "$stage"' EXIT
./build.sh "$stage/Wiz.app"
ln -s /Applications "$stage/Applications"
cp Install.md "$stage/Read me.md"
hdiutil create -quiet -ov -format UDZO -volname Wiz -fs HFS+ -srcfolder "$stage" "build/$name"
hdiutil verify "build/$name"
cd build
shasum -a 256 "$name" > "$name.sha256"
