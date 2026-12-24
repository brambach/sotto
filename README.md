# Sotto

Hold **fn** to dictate on your Mac. Let go and Sotto pastes your words at the cursor.

<p align="center">
  <img src="docs/images/recording.png" width="246" alt="Sotto’s 19 bars respond to your voice">
  <img src="docs/images/transcribing.png" width="246" alt="The bars settle into dots while Sotto transcribes">
</p>

## Install

You’ll need an Apple silicon Mac running **macOS 26 or later** and Xcode 26 or later with Swift 6.2 or newer. Open Xcode once before installing.

Run this in Terminal to install or update Sotto.

```sh
curl -fsSL https://raw.githubusercontent.com/brambach/sotto/main/scripts/install.sh | bash
```

The [installer](scripts/install.sh) builds the latest `main` in a temporary folder, verifies the signature and opens `/Applications/Sotto.app`. An update quits the running copy, so finish any dictation first.

### Install with your AI agent (Grok Bot, Claude Code, Codex)

Copy this prompt into an agent with terminal access on your Mac.

```text
Install Sotto from https://github.com/brambach/sotto on this Mac.
Check the requirements, review scripts/install.sh and scripts/Install.swift,
then run the installer. Verify that /Applications/Sotto.app opens.
Leave the macOS permission prompts to me.
```

## How it works

- **Offline dictation.** NVIDIA Parakeet TDT v3 runs on the Apple Neural Engine and CPU through Core ML and [FluidAudio](https://github.com/FluidInference/FluidAudio). Once the model downloads, dictation works offline. No account, cloud transcription or telemetry.
- **Small footprint.** Built in Swift with AppKit and SwiftUI, Sotto takes about 9 MB on disk. It used about 13 MB of memory at idle in testing, with the model unloaded. By default, Sotto unloads Parakeet after five minutes of inactivity.
- **Bluetooth audio.** Auto picks a wired or USB mic first, then the built-in mic. AirPods Max stayed at 48 kHz stereo in testing with both inputs. You can choose a different mic in Settings.

## First dictation

The glass setup window walks you through three steps in about 30 seconds, plus time for the 483 MB download and the first Core ML load.

1. Grant **Microphone** and **Accessibility** access. Sotto uses Accessibility for the global shortcut and Paste.
2. Click **Download model** to install Parakeet. Sotto verifies each file against a pinned SHA-256 digest.
3. Hold **fn** in the test box, say a sentence and release. Click **Done** and try it in another app.

<p align="center">
  <img src="docs/images/onboarding.png" width="420" alt="Sotto setup with Microphone and Accessibility permissions">
</p>

If **fn** opens the emoji picker, set the Globe key to **Do Nothing** in System Settings → Keyboard, or pick another shortcut in Sotto.

## From the menu bar

Click the waveform to see your last ten transcripts, then click one to copy it. Open Settings to change the mic, enable **Hold or toggle**, adjust when the model unloads or launch Sotto at login. Press **Esc** to cancel a recording.

**Tactile sounds** are on by default. A soft thock marks the start and end of recording. A double tap follows a paste when Sotto can verify that the cursor advanced. Adjust the volume in Settings or turn sounds off.

<p align="center">
  <img src="docs/images/menu.png" width="326" alt="Recent transcripts with one-click copy">
  <img src="docs/images/settings.png" width="326" alt="Settings for the shortcut, microphone, model and text cleanup">
</p>

## Privacy and paste

Sotto keeps audio in memory and clears recent transcripts when you quit. Text cleanup runs locally and is off by default. You can remove English fillers or use Apple Intelligence for punctuation and capitalization.

Allow clipboard access when macOS asks. Sotto temporarily copies the transcript, sends Command-V and restores the previous clipboard after 750 ms unless you’ve copied something else. Other apps with clipboard access can read the temporary text. If the destination changes or Sotto detects a secure field, you can copy the transcript from **Recent**.

## Build and run

To work on Sotto or try it without installing into `/Applications`, build from source.

```sh
git clone https://github.com/brambach/sotto.git
cd sotto
swift test
./scripts/build.sh
open dist/Sotto.app
```

The script uses a local Apple Development certificate if it finds one. Otherwise it signs the app ad hoc. You don’t need a paid developer account. [Signing and development notes](docs/development.md)

## License

Sotto uses the [MIT License](LICENSE). [FluidAudio](Resources/Licenses/FluidAudio.txt) and [fastcluster](Resources/Licenses/fastcluster-LICENSE.md) retain their own licenses.

Sotto downloads the [FluidInference Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) of [NVIDIA Parakeet TDT v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) separately from Hugging Face under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
