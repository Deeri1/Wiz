<img src="tools/Wiz.png" width="84" alt="Wiz app icon">

# Wiz

English live captions for your Mac. Caption a video, follow a conversation through your microphone, or see both in one floating glass panel. Speech recognition runs on your Mac.

**[Download Wiz for Apple silicon](https://github.com/Deeri1/Wiz/releases/latest/download/Wiz-0.3.2-arm64.dmg)** · [Installation help](Install.md) · [Releases and checksums](https://github.com/Deeri1/Wiz/releases)

Requires **macOS 26 or later** and **Apple silicon**. No browser extension, account, or subscription.

![Wiz displaying separate Mac and microphone captions with provisional words in dimmer text](docs/images/captions.png)

## Get started

<img align="right" src="docs/images/menu.png" width="228" alt="Wiz menu with Mac + microphone and Balanced selected">

1. Open the DMG, drag Wiz into Applications, then launch Wiz. This preview is ad hoc signed and has not been notarized by Apple. See [first-open instructions](Install.md) if macOS blocks it.
2. Click the **captions bubble** in the menu bar. Choose **Mac audio**, **Microphone**, or **Mac + microphone**.
3. Choose **Start captions** and allow the requested audio permissions. **Control–Option–C** toggles captions when available.

Wiz starts with capture off. It has no Dock icon. macOS may need to download the English speech model once.

## Choose a microphone

Open **Microphone input** in the Wiz menu. **System Default** follows macOS. Choose an individual device to remember it for Wiz only. Selecting an input leaves the audio source unchanged. Use **Microphone** or **Mac + microphone** to caption it.

Switching inputs briefly reconnects capture and keeps the transcript. If your chosen microphone disconnects, Wiz waits for it to return. Mac audio captions continue in combined mode. You can choose another device at any time.

## Speech detection

Speech detection is on by default. While captions are enabled, Wiz monitors the selected inputs independently. Silent audio callbacks are skipped after a short tail. A level check and a local voice detector then decide when to send audio for transcription. There is no app polling or network service.

Wiz keeps up to half a second of recent audio in memory to catch the start of a phrase. It sends about two more seconds after speech stops so the recognizers can finish. They stay ready between phrases. The microphone remains active in microphone modes until you stop captions.

Singing or speech-like sounds can trigger captions. If very quiet voices are missed, uncheck **Speech detection** in the Wiz menu. Changing the setting restarts capture and keeps your transcript.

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

Wiz scrolls up to three lines and keeps each active audio source visible. Turn on **Click-through** in the menu bar to interact with windows underneath the captions. Turn it off to use the overlay controls again.

Hover over the captions to reveal the text size, save, and stop controls.

![Wiz showing its title bar and controls on hover](docs/images/controls.png)

| To | Action |
| --- | --- |
| Move the panel | Drag the text or the title that appears on hover. |
| Change its size | Drag an edge. Height adjusts in whole lines, up to three, with room for each active source. |
| Change contrast or type size | Use Glass opacity or text controls in the menu bar. |
| Save a transcript | Choose Save transcript during a session or after stopping, before starting another session or quitting. |

Mac audio mixes all playing apps and tabs. Combined mode shows separate Mac and microphone streams. Use headphones to avoid duplicate captions. Wiz does not identify individual speakers. Recognition can make mistakes, and the last words may still be provisional when you stop.

## Privacy

Wiz uses Core Audio, AVAudioEngine and Apple's on-device SpeechAnalyzer. Wiz sends no audio or captions to a server, saves no recordings, and contains no analytics. Captions disappear after five seconds of inactivity. Text stays in memory for export until you quit or start a new session. Only **Save transcript** writes that text to a file. Choose a local folder if you want to avoid cloud sync.

## Build and test

On an Apple silicon Mac with Apple Command Line Tools and the macOS 26 SDK or newer, run the following from the repository root.

```sh
./build.sh
open build/Wiz.app
```

Run `./tools/test.sh` for a two-stream test using synthesized speech and the English model. It does not access the microphone or desktop audio. Run `./package.sh` to create a DMG and SHA-256 checksum in `build/`. Ad hoc builds may need fresh permission grants.

## Credits

Wiz bundles [Silero VAD](https://github.com/snakers4/silero-vad) v6.0.0, converted to Core ML by [FluidInference](https://huggingface.co/FluidInference/silero-vad-coreml/tree/b419383c55c110e2c9271fa6ee0ea83d03c70d96/silero-vad-unified-v6.0.0.mlmodelc). See the [Silero license](Resources/Silero-LICENSE) and [FluidAudio license](Resources/FluidAudio-LICENSE).

SystemAudioTap.swift adapts Mathieu Jouhet's [Subtitles at dfe4b08](https://github.com/daformat/subtitles/tree/dfe4b08) under the [BSD Zero Clause License](Subtitles-LICENSE).
