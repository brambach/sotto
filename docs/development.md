# Developing Sotto

Run the [build commands](../README.md#build-and-run) from a fresh clone. The release targets macOS 15.4. Building requires a [compatible Xcode 26 toolchain](https://developer.apple.com/xcode/system-requirements) on macOS 15.6 or later. The app lives in `dist/Sotto.app`. Its helper runs Parakeet in a separate process so unloading the model releases its memory.

## Signing

`./scripts/build.sh` signs the helper and app with the first available Apple Development identity. Set `SIGN_IDENTITY` to a certificate name or fingerprint to pick one, or run `SIGN_IDENTITY=- ./scripts/build.sh` to force ad hoc signing. The build is for local use and isn’t notarized.

Keep the app in a stable location before granting permissions or enabling launch at login. macOS may ask you to grant permissions again after an ad hoc rebuild.

## Tests

`swift test` runs the unit tests without a microphone or model. Four additional tests run only when you opt in.

After building the release app and downloading Parakeet in setup, run

```sh
SOTTO_MODEL_DIR="$HOME/Library/Application Support/Sotto/Parakeet-v3" swift test --filter offline
```

One test sends speech through the signed helper twice and unloads between requests. Another replays a human recording through the shortcut handler, audio conversion, Parakeet, a saved correction, paste and confirmation. It uses synthetic key events, a private pasteboard and an in-process Mac text editor. It never sends keys to the active app. It also checks Escape and a changed destination. Use **Verify model** in Settings to replace missing or damaged files.

To test microphone routing, quit other apps using the mic and run this from a terminal with microphone access.

```sh
SOTTO_CHECK_INPUT=1 swift test --filter microphoneRouting
```

The test briefly opens the mic Automatic picks and the built-in mic, counts frames and discards the audio. It checks that Bluetooth mics stay idle, the output format stays the same and capture stops.

After building the app, run `SOTTO_CHECK_SOUNDS=1 swift test --filter tactilePlaybackRoute` to play all three bundled sounds. This checks the output device, sample rate and channel count during playback and verifies that Bluetooth microphones stay idle.

## Screenshots

Run `./scripts/build.sh --screenshots` for a single preview or `./scripts/build.sh --screenshots --matrix` for both appearances and all four styles. The second command writes to `.build/screenshots/{light,dark}/{system,clear,tinted,dark}/`. Keep Sotto in front during each capture. The preview checks window focus, transparent corners, the menu anchor, the sample correction and dismissal of the recording panel.

The preview has its own bundle ID and preferences. It uses a sample microphone name, synthetic meter levels and sample transcripts. ScreenCaptureKit captures individual windows from the preview process. AppKit draws the status button alone. To check one variant, run `SOTTO_SCHEME=dark SOTTO_GLASS=clear ./scripts/build.sh --screenshots`.

See the [screenshot gallery](images/redesign/) for the original and redesigned windows.

## Where to make a change

- [Appearance.swift](../Sources/Sotto/Appearance.swift) defines shared spacing, corner radii and glass styles. Use the system font and semantic colors. Give reading and editing areas a standard window background. The pill, setup symbol, Settings sample and Back button use the shared glass modifier.
- [Main.swift](../Sources/Sotto/Main.swift) manages the status item, transient popover and native windows. Only the active setup editor accepts test dictation. [SettingsView.swift](../Sources/Sotto/SettingsView.swift) records shortcuts while the recorder is active.
- [Corrections.swift](../Sources/SottoCore/Corrections.swift) finds whole phrases and tries the fewest neighboring words that separate a changed use from every exception. It looks up to two words each way and tries the left first on ties. If the examples conflict, Save stays disabled. Untouched words keep their spelling and punctuation.
- [CorrectionStore.swift](../Sources/Sotto/CorrectionStore.swift) saves approved rules. The example sentences stay in memory. Clearing Recent or quitting discards them. A right click on a transcript lets you copy the original or apply today’s rules.
- [Recognizer.swift](../Sources/Sotto/Recognizer.swift) and [the helper](../Sources/SottoEngine/Main.swift) exchange a little-endian UInt32 then mono 16 kHz Float32 audio. A positive length counts bytes. Zero is setup. The reserved value UInt32.max opens the installed model offline and replies with empty text. Each reply is one line of JSON. Keep setup out of the dictation path.
- [Pill.swift](../Sources/Sotto/Pill.swift) owns the nonactivating panel, system material and level meter. The meter stops sampling on release. The checkmark needs a positive insertion check even with sounds off.
