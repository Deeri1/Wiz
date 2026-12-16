#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc Recognition.swift tools/ReconcileTest.swift -o build/reconcile
build/reconcile
swiftc -target arm64-apple-macos26 Recognition.swift Speech.swift VoiceActivity.swift Microphones.swift SystemAudioTap.swift AudioRoutes.swift CaptionLayout.swift tools/LiveTest.swift -o build/liveTest
build/liveTest
say -v Samantha -o build/test.aiff 'Welcome to Wiz. This is a test of live captions on your computer.'
afconvert -f WAVE -d LEI16@16000 build/test.aiff build/voice.wav
swiftc -O -target arm64-apple-macos26 Recognition.swift Speech.swift VoiceActivity.swift Microphones.swift SystemAudioTap.swift tools/VoiceTest.swift -o build/voiceTest
build/voiceTest build/voice.wav
swiftc -target arm64-apple-macos26 Recognition.swift Speech.swift VoiceActivity.swift Microphones.swift SystemAudioTap.swift tools/Smoke.swift -o build/test
for mode in --balanced --fast --standard; do
    build/test build/test.aiff "$mode" > "build/results$mode"
    for stream in 0 1; do
        grep -Ei "^$stream .*captions.*true$" "build/results$mode"
    done
done
say -v Samantha -r 170 -o build/intro.aiff 'The quick brown fox jumps over the lazy dog.'
swiftc -O -target arm64-apple-macos26 Recognition.swift Speech.swift VoiceActivity.swift Microphones.swift SystemAudioTap.swift tools/MusicTest.swift -o build/musicTest
build/musicTest build/intro.aiff
