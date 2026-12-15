#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
say -v Samantha -o build/test.aiff 'Welcome to Wiz. This is a test of live captions on your computer.'
swiftc -target arm64-apple-macos26 Speech.swift SystemAudioTap.swift tools/Smoke.swift -o build/test
for mode in --fast --standard; do
    build/test build/test.aiff "$mode" > build/results
    for stream in 0 1; do
        grep -Ei "^$stream .*captions.*true$" build/results
    done
done
