# Install Wiz

Balanced recognition is on by default. Open the Wiz menu and choose Fast or Accurate to use a single speech engine.

Wiz requires an Apple silicon Mac (M1 or newer) running macOS 26 or later.

1. Quit any running copy of Wiz. Save your transcript first if you want to keep it.
2. Drag Wiz into Applications and eject the disk image.
3. Open Wiz from Applications. Look for the captions bubble in the menu bar. Wiz has no Dock icon.
4. Choose Mac audio, Microphone, or Mac + microphone and click Start captions. Control–Option–C toggles captions when available.
5. Allow the requested audio access. The first session may need an English speech model from Apple. Play a video with speech to try it.

## If macOS blocks opening Wiz

This preview uses an ad hoc signature. Apple has not notarized it. Only proceed if you trust the source and have verified the download. After trying to open the app, go to System Settings → Privacy & Security and look for Open Anyway. See [Apple’s guidance](https://support.apple.com/en-us/102445). Do not ignore malware or damaged-file warnings.

## Music and microphone filtering

Wiz sends Mac audio directly to the recognizers as soon as audio starts. Instrumental introductions and vocals both pass through. During digital silence, Wiz stops forwarding samples after a short tail. Songs with overlapping instruments can still be difficult to transcribe.

In microphone modes, **Filter non-speech on mic** is optional and off by default. It uses a local voice detector and up to 500 ms of recent audio to reduce background noise sent for transcription. Leave it off for singing or very soft speech. The filter never applies to Mac audio. Changing the setting restarts capture and keeps your transcript. Stop captions to release the microphone.

## If captions stay blank

Check System Settings → Privacy & Security → Screen & System Audio Recording (system audio only) or Microphone. Quit and reopen Wiz after changing permissions. Wiz follows the default audio devices automatically unless you choose a specific microphone under **Microphone input**. If that input is disconnected, choose **System Default** or reconnect the device. If it stays silent after a device switch, stop and restart captions. In combined mode, use headphones to keep the microphone from picking up the speakers.

## Saving text

Choose Save transcript from the menu while captioning or after stopping. A new session or quitting clears unsaved text. No audio recording is saved.


## Clicking through captions

Enable Click-through in the Wiz menu to use the app beneath the glass. Turn it off in the menu to move or resize the overlay. Hide preview closes the sample panel without starting capture.

## AirPods and other Bluetooth headsets

Using a Bluetooth headset for both input and output can reduce playback quality when macOS activates the headset microphone. For higher-quality playback, keep the AirPods as your Mac output and select **Microphone input → MacBook Pro Microphone** (or another separate microphone) in Wiz. Choose **Mac + microphone** for both caption streams. [Apple explains Bluetooth playback quality](https://support.apple.com/en-us/102217).
