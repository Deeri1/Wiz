#!/bin/bash
# Feed synthetic speech at the same cadence as a 512-frame, 48 kHz audio tap.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -target arm64-apple-macos26 Recognition.swift Speech.swift VoiceActivity.swift Microphones.swift SystemAudioTap.swift tools/Latency.swift -o build/latency
i=0
for phrase in 'The quick brown fox jumps over the lazy dog. Please check the weather before leaving home.' \
              "Good morning everyone. Today we're testing how quickly captions appear on screen." \
              'When the train arrives, please take your bags and exit through the nearest door.'; do
    rate=175
    if [ "$i" = 0 ]; then rate=170; fi
    say -v Samantha -r "$rate" -o build/speech.aiff "$phrase"
    afconvert -f AIFF -d BEI16@48000 build/speech.aiff build/sample.aiff
    for mode in --balanced --standard --fast; do
        log="build/latency-$i$mode.log"
        build/latency build/sample.aiff "$mode" > "$log"
        awk -v name="$mode" '$2=="P" && !seen++ {print name, "first partial", $1, "ms"} $1=="CPU" {print "Process CPU seconds", $2} END {if (!seen) exit 1}' "$log"
    done
    i=$((i+1))
done
