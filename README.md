# Wiz

Live English captions for Apple silicon Macs running macOS 26 or later. Wiz lives in the menu bar. Capture is off at launch.

## Use

1. Open Wiz and click the captions bubble in the menu bar.
2. Choose Mac audio, Microphone, or Mac + microphone. Use headphones in combined mode to avoid hearing speakers twice.
3. Choose Start captions or press Control–Option–C. Allow the requested macOS audio permissions. If system sound stays silent, check System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen Wiz.
4. Drag the title or caption text to move the glass panel. Resize from an edge. Height follows the captions up to the maximum you set by dragging a horizontal edge. Hover for controls. Use Preview overlay to adjust it without recording.
5. Stop with the same shortcut. Choose Save transcript before starting another session or quitting. Export includes source labels and any provisional text still on screen at stop.

Captions disappear after five seconds of inactivity. Session text stays in memory for optional export until the next successful start or quit. Wiz writes no recordings and uses Apple's on-device SpeechAnalyzer. macOS may need a one-time English model download. No account, remote transcription, analytics or update service.

## Build

Install Apple Command Line Tools with a macOS 26 or newer SDK. Run `./build.sh` then `open build/Wiz.app`. This local build uses ad hoc signing. macOS may ask for permissions again after rebuilding. Restart capture after switching audio hardware.

## Credits

SystemAudioTap.swift adapts Mathieu Jouhet's [Subtitles at dfe4b08](https://github.com/daformat/subtitles/tree/dfe4b08) under the [BSD Zero Clause License](Subtitles-LICENSE). Wiz uses native AppKit and SwiftUI Liquid Glass.
