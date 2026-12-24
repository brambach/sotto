# Developing Sotto

Run the [build commands](../README.md#build-and-run) from a fresh clone. The app lives in `dist/Sotto.app`. Its helper runs Parakeet in a separate process so unloading the model releases its memory.

## Signing

`./scripts/build.sh` signs the helper and app with the first available Apple Development identity. Set `SIGN_IDENTITY` to a certificate name or fingerprint to pick one, or run `SIGN_IDENTITY=- ./scripts/build.sh` to force ad hoc signing. The build is for local use and isn’t notarized.

Keep the app in a stable location before granting permissions or enabling launch at login. macOS may ask you to grant permissions again after an ad hoc rebuild.

## Tests

`swift test` runs the unit tests without a microphone or model. Three additional tests run only when you opt in.

After building the release app and downloading Parakeet in setup, run

```sh
SOTTO_MODEL_DIR="$HOME/Library/Application Support/Sotto/Parakeet-v3" swift test --filter offlineReleaseEngine
```

This sends a short speech fixture from FluidAudio’s tests through the signed helper twice, unloading between requests. Use **Verify model** in Settings to replace missing or damaged files.

To test microphone routing, quit other apps using the mic and run this from a terminal with microphone access.

```sh
SOTTO_CHECK_INPUT=1 swift test --filter microphoneRouting
```

The test briefly opens the mic Auto picks and the built-in mic, counts frames and discards the audio. It checks that Bluetooth mics stay idle, the output format stays the same and capture stops.

After building the app, run `SOTTO_CHECK_SOUNDS=1 swift test --filter tactilePlaybackRoute` to play all three bundled sounds. This checks the output device, sample rate and channel count during playback and verifies that Bluetooth microphones stay idle.

## Screenshots

Run `./scripts/build.sh --screenshots` to render the native windows with sample transcripts in `.build/screenshots/`. The preview captures only its own windows. Check the selected microphone name before sharing a screenshot.
