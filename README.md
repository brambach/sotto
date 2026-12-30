# Sotto

Hold **fn** to dictate on your Mac. Let go and Sotto pastes your words at the cursor.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/redesign/after/dark/system/recording.png">
    <img src="docs/images/redesign/after/light/system/recording.png" width="232" alt="The glass pill responds to your voice">
  </picture>
</p>

The pill disappears when you let go. If transcription takes more than half a second, three dots appear. You’ll still see a warning if something goes wrong.

## Learn from edits

Fix “Call rose” to “Call Rose” in your editor twice, in separate dictations. Next time Sotto writes “Call Rose” and leaves “bring a rose” alone. It checks the words right before the correction, so a spelling stays in context.

A small plus appears on the menu bar waveform when Sotto learns a spelling. Click it to see the word and choose **Undo**. You can also review every learned spelling in **Corrections**. The plus appears at most once every half hour. It stays still and never shows the word in the menu bar.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/learning/dark/learned-menu.png">
    <img src="docs/images/learning/light/learned-menu.png" width="360" alt="Sotto learned Rose. Undo sits beside the word above Recent.">
  </picture>
</p>

Sotto needs a Mac editor that reports the pasted text, cursor and changes through Accessibility. After a verified paste, it watches that insertion for up to ten seconds. It skips first words, rewrites and ambiguous changes. **Settings → Corrections → Learn from my edits** turns off both learning and the use of automatically learned spellings. Rules you add yourself keep working.

## Teach Sotto when a word is a name

If Sotto types “Call rose and bring a rose,” click the pencil in **Recent**. Select “rose” and enter “Rose” under **Write instead**. Uncheck the flower. Sotto shows you the rule before it saves anything. Next time it’ll write **Call Rose and bring a rose.**

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/redesign/after/dark/system/corrections.png">
    <img src="docs/images/redesign/after/light/system/corrections.png" width="472" alt="Two examples change to Rose after call. The flower stays lowercase.">
  </picture>
</p>

**Copy corrected text** puts the fixed sentence on your clipboard. **Save correction** applies the rule to future dictations. You can edit or delete it in **Corrections**. Manual corrections take priority over automatic ones.

## Install

This branch targets Apple silicon with **macOS 15.4 or later**. Liquid Glass and Apple Intelligence cleanup require macOS 26. On Sequoia, Sotto uses standard Mac materials and you can still remove fillers.

Building from source requires macOS 15.6 or later and a [compatible Xcode 26 or newer](https://developer.apple.com/xcode/system-requirements) with Swift 6.2 or newer. Open Xcode once before building.

For the published version on macOS 26, run this in Terminal to install or update Sotto.

```sh
curl -fsSL https://raw.githubusercontent.com/brambach/sotto/main/scripts/install.sh | bash
```

To try this branch, run `./scripts/install.sh --local` in your checkout. It builds the files on disk, verifies the signature and opens `/Applications/Sotto.app`. Finish any dictation first. An update quits the installed copy and clears Recent. Without `--local`, the installer downloads `main`.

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
- **Small footprint.** Sotto starts loading Parakeet in a separate process while you talk and unloads it after five minutes of inactivity by default. See the [timing and memory measurements](docs/measurements.md).
- **Bluetooth audio.** Automatic picks a wired or USB mic first, then the built-in mic. AirPods Max stayed at 48 kHz stereo in testing with both inputs. You can choose a different mic in Settings.

## First dictation

The setup window walks you through three steps in about 30 seconds, plus time for the 483 MB download and the first Core ML load.

1. Grant **Microphone** and **Accessibility** access. Sotto uses Accessibility for the global shortcut and Paste.
2. Click **Download Model** to install Parakeet. Sotto verifies each file against a pinned SHA-256 digest.
3. Hold **fn** in the test box, say a sentence and release. Click **Done** and try it in another app.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/redesign/after/dark/system/permissions.png">
    <img src="docs/images/redesign/after/light/system/permissions.png" width="420" alt="Sotto setup with Microphone and Accessibility permissions">
  </picture>
</p>

If **fn** opens the emoji picker, set the Globe key to **Do Nothing** in System Settings → Keyboard, or pick another shortcut in Sotto.

If Accessibility already shows Sotto as enabled, macOS may have approved an older build. In Sotto’s setup or Settings, click **Show This Copy in Finder**. Remove the old entry from Accessibility, drag in this copy and turn it on. Sotto checks again while the window’s open. [How to keep permissions between builds](docs/development.md#signing)

## From the menu bar

Click the waveform to see your last ten transcripts, then click one to copy it. Open Settings to change the mic, enable **Hold or toggle**, adjust when the model unloads or launch Sotto at login. Press **Esc** to cancel a recording.

Open **Settings** with Command-Comma while Sotto is active. Under **Appearance**, choose Automatic, Clear, Tinted, or Dark for the recording indicator and glass accents. [Compare the four styles in light and dark mode.](docs/images/redesign/)

**Tactile sounds** are on by default. A short tap marks the start and end of recording. A double tap follows a paste when Sotto can verify that the cursor advanced. Adjust the volume in Settings or turn sounds off.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/redesign/after/dark/system/menu.png">
    <img src="docs/images/redesign/after/light/system/menu.png" width="326" alt="Recent transcripts with one-click copy">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/learning/dark/settings.png">
    <img src="docs/images/learning/light/settings.png" width="326" alt="Settings for the shortcut, microphone, automatic learning and excluded apps">
  </picture>
</p>

## Privacy and paste

Sotto keeps audio in memory and clears recent transcripts when you quit. A single edit stays in memory for up to a day while Sotto’s running. A repeated fix saves the two spellings and one or two preceding words in local preferences. Clearing Recent also clears pending edits. Saved rules stay until you remove them, undo an applied correction or reach the limit of 100 automatic rules.

Sotto skips learning and Recent in recognized secure fields, known password managers and common terminal apps. Add your own exclusions in **Settings → Corrections → Choose App**. Switching apps mid-dictation discards that take. Sotto doesn’t read Contacts, scan windows or record keystrokes.

Text cleanup runs locally and is off by default. You can remove English fillers or use Apple Intelligence for punctuation and capitalization.

Allow clipboard access when macOS asks. Sotto temporarily copies the transcript, sends Command-V and restores the previous clipboard after 750 ms unless you’ve copied something else. Other apps with clipboard access can read the temporary text. If a paste fails and Sotto kept the transcript, click the transcript in **Recent** to copy it. Sotto blocks paste in recognized secure fields.

## Build and run

To test a branch with your usual permissions, install it in the same place each time.

```sh
git clone https://github.com/brambach/sotto.git
cd sotto
git switch feat/self-learning
swift test
./scripts/install.sh --local
```

For a build you can inspect without replacing the installed app, run `./scripts/build.sh`. It writes `dist/Sotto.app`. The script uses a local Apple Development certificate if available. Ad hoc builds work without a developer account, but macOS can ask again after a rebuild. [Signing and development notes](docs/development.md)

## Contributing

Start with a pair of sentences, one to fix and one to leave alone. Add them to [CorrectionTests.swift](Tests/SottoCoreTests/CorrectionTests.swift). The [matching code](Sources/SottoCore/Corrections.swift) runs without a mic or model. For engine work, start at [SottoEngine](Sources/SottoEngine/Main.swift) and the [helper benchmark](scripts/benchmark.py). The [roadmap](ROADMAP.md) ranks the next experiments.

## License

Sotto uses the [MIT License](LICENSE). [FluidAudio](Resources/Licenses/FluidAudio.txt) and [fastcluster](Resources/Licenses/fastcluster-LICENSE.md) retain their own licenses.

Sotto downloads the [FluidInference Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) of [NVIDIA Parakeet TDT v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) separately from Hugging Face under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
