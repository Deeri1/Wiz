<img src="tools/Wiz.png" width="84" alt="Wiz app icon">

# Wiz

English live captions for your Mac. Caption a video, follow a conversation through your microphone, or see both in one floating glass panel. Speech recognition runs on your Mac.

**[Download Wiz for Apple silicon](https://github.com/Deeri1/Wiz/releases/latest/download/Wiz-0.5.0-arm64.dmg)** · [Installation help](Install.md) · [Releases and checksums](https://github.com/Deeri1/Wiz/releases)

Requires **macOS 26 or later** and **Apple silicon**. No browser extension, account, or subscription.

![Wiz displaying separate Mac and microphone captions with provisional words in dimmer text](docs/images/captions.png)

## Get started

1. Open the DMG, drag Wiz into Applications, then launch Wiz. This preview is ad hoc signed and has not been notarized by Apple. See [first-open instructions](Install.md) if macOS blocks it.
2. Click the **captions bubble** in the menu bar. Choose **Mac audio**, **Microphone**, or **Mac + microphone**.
3. Choose **Start captions** and allow the requested audio permissions. **Control–Option–C** toggles captions when available.

Wiz starts with capture off by default. It has no Dock icon. macOS may need to download the English speech model once.

## Personalize Wiz

<img align="right" src="docs/images/settings.png" width="310" alt="Wiz appearance settings with a live glass preview, font, color and line controls">

Open **Settings** from the menu bar.

- **Appearance** changes the glass opacity, font, size, color, line limit (1–6) and hide delay (1–30 seconds or Never). Each active source keeps at least one line.
- **Shortcuts** lets you record global keys for starting or stopping, pausing or resuming, and cycling audio sources.
- **General** controls opening at login, starting capture on launch and moving captions to the pointer’s display at session start or when switching Spaces. Use **Move to display** to choose a connected screen manually.
- **Check now** contacts GitHub for the latest release. Automatic checks are off by default. If enabled, Wiz checks at launch and daily while open. Updates are installed manually.

Choose **Pause captions** to release the audio inputs and keep the current transcript. **Resume captions** continues the same session. **Caption history** shows the current or most recently stopped session, including provisional text. Save it before starting a new session or quitting.

<br clear="right">

## Choose a microphone

Open **Microphone input** in the Wiz menu. **System Default** follows macOS. Choose an individual device to remember it for Wiz only. Selecting an input leaves the audio source unchanged. Use **Microphone** or **Mac + microphone** to caption it.

Switching inputs briefly reconnects capture and keeps the transcript. If your chosen microphone disconnects, Wiz waits for it to return. Mac audio captions continue in combined mode. You can choose another device at any time.

## Audio and silence

Wiz starts transcription when audio arrives. Mac audio and microphone input each pass directly to the recognizers, including quiet voices and singing over music. Wiz skips digital silence after four seconds to let the recognizers finish a phrase. Stop captions to release the microphone.

## Recognition modes

Choose a mode under **Recognition** in the Wiz menu. Each input has its own recognition session.

| Mode | What you see |
| --- | --- |
| Fast | Apple's on-device dictation engine streams provisional words. |
| Balanced | Dictation appears in dimmer text. The speech transcriber revises it in place while newer words stay visible. |
| Accurate | The speech transcriber runs alone. Its first update usually takes longer. |

**Balanced is the default.** Wiz remembers any mode you choose under Recognition. Switching recognition modes restarts capture and retains session text. No mode delays playback.

Balanced uses more processing power and can still misrecognize speech. The engines can disagree on sentence boundaries. Export uses the reviewer's completed phrases and the latest draft for any unfinished speech. Pause briefly before stopping to let corrections arrive.

<br clear="right">

Run `./tools/benchmark.sh` to compare all three modes on three synthetic clips. It measures time from first audible sample to first provisional result on the main thread, excluding setup, hardware capture and screen rendering. Process CPU time excludes system services. See `build/latency-*.log` for timestamped results.

## Using the overlay

Wiz defaults to three lines and keeps each active audio source visible. Turn on **Click-through** in the menu bar to interact with windows underneath the captions. Turn it off to use the overlay controls again.

Hover over the captions to reveal the text size, save, and stop controls.

![Wiz showing its title bar and controls on hover](docs/images/controls.png)

| To | Action |
| --- | --- |
| Move the panel | Drag the text or the title that appears on hover. |
| Change its size | Drag an edge. Height adjusts in whole lines, up to your chosen limit, with room for each active source. |
| Change contrast or type size | Open **Settings → Appearance** for a live preview. |
| Save a transcript | Choose Save transcript during a session or after stopping, before starting another session or quitting. |

Mac audio mixes all playing apps and tabs. Combined mode shows separate Mac and microphone streams. Use headphones to avoid duplicate captions. Wiz does not identify individual speakers. Recognition can make mistakes, and the last words may still be provisional when you stop.

## Privacy

Wiz uses Core Audio, AVAudioEngine and Apple's on-device SpeechAnalyzer. Wiz sends no audio or captions to a server, saves no recordings, and contains no analytics. By default, captions disappear five seconds after the last text change. Text stays in memory for export until you quit or start a new session. Only **Save transcript** writes that text to a file. Choose a local folder if you want to avoid cloud sync.

## Build and test

On an Apple silicon Mac with Apple Command Line Tools and the macOS 26 SDK or newer, run the following from the repository root.

```sh
./build.sh
open build/Wiz.app
```

Run `./tools/test.sh` for a two-stream test using synthesized speech and the English model. It does not access the microphone or desktop audio. Run `./package.sh` to create a DMG and SHA-256 checksum in `build/`. Ad hoc builds may need fresh permission grants.

## Credits

SystemAudioTap.swift adapts Mathieu Jouhet's [Subtitles at dfe4b08](https://github.com/daformat/subtitles/tree/dfe4b08) under the [BSD Zero Clause License](Subtitles-LICENSE).
