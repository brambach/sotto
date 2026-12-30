# Developing Sotto

Run the [build commands](../README.md#build-and-run) from a fresh clone. The release targets macOS 15.4. Building requires a [compatible Xcode 26 toolchain](https://developer.apple.com/xcode/system-requirements) on macOS 15.6 or later. The app lives in `dist/Sotto.app`. Its helper runs Parakeet in a separate process so unloading the model releases its memory.

## Signing

Run `./scripts/install.sh --local` to build this checkout, including uncommitted changes. To try a branch that predates this installer, run `./scripts/install.sh --local /path/to/other/checkout` from here. This uses the current scripts with the other checkout’s sources and resources. Its own old scripts still use their original settings.

Without arguments, this checkout’s installer builds the latest public `main` in a temporary directory. A script piped to Bash has to get its build scripts from `main` too. Until `main` includes these changes, use this checkout for stable signing.

The release app, local installer and screenshot preview use one bundle ID and signing identity. The default ID is `org.sottoapp.Sotto` from [Info.plist](../Resources/Info.plist). The build signs SottoEngine first, then the app. It uses the only Apple Development certificate available, asks you to choose if there are several and warns before signing ad hoc if there’s none. Local builds aren’t notarized.

To keep an existing installation’s permissions and saved corrections, check its ID and signer before your first build.

```sh
codesign -dvv -r- /Applications/Sotto.app
security find-identity -v -p codesigning
```

For a one-off build, set `SOTTO_BUNDLE_ID` and `SIGN_IDENTITY` in the environment. The latter accepts a certificate name, its fingerprint or `-` for ad hoc signing. For every checkout on this Mac, create `~/.config/sotto/build.plist` once. Use the installed ID and the matching fingerprint from the commands above.

```sh
config="$HOME/.config/sotto/build.plist"
mkdir -p "$(dirname "$config")"
plutil -create xml1 "$config"
plutil -insert BundleIdentifier -string "$(plutil -extract CFBundleIdentifier raw /Applications/Sotto.app/Contents/Info.plist)" "$config"
plutil -insert SigningIdentity -string 'YOUR_CERTIFICATE_FINGERPRINT' "$config"
```

Environment variables take priority over the file. The build prints the choices and fails if a pinned certificate is unavailable. Keep the private key in Keychain. A certificate renewal may require updating the fingerprint.

### What macOS checks

macOS remembers a signed app by its [designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). Sotto’s Apple Development builds include the bundle ID, certificate name and Apple signing chain in that rule. Changing just the bundle ID can leave an enabled entry named Sotto that belongs to another build. A reset for the new ID can’t transfer the old permission. The helper gets audio over a pipe. Only Sotto opens the mic, handles shortcuts and pastes.

Keep using `/Applications/Sotto.app` so you can tell which copy you’re launching. The installer checks the ID and tests each signed app against the other’s requirement before quitting Sotto and swapping the bundles. If you intend to change identities, quit Sotto and move the previous app aside first. Expect to grant access again. Two ad hoc builds can replace each other, but their signatures can change with the code.

Sotto needs Microphone and Accessibility. Its [active keyboard tap](https://developer.apple.com/videos/play/wwdc2019/701/?time=2132) consumes shortcuts. Input Monitoring alone only permits listening. Sotto checks Accessibility with `AXIsProcessTrusted()`, checks the microphone separately and verifies that the tap started. Setup and Settings retry while open. If a switch already looks right, follow the instructions for that copy in [First dictation](../README.md#first-dictation).

To check a fresh launch, quit Sotto first. These commands open the installed app and write its process ID, permissions, shortcut status and readiness to a temporary file. The app stays open.

```sh
report=$(mktemp)
open -n --stdout "$report" /Applications/Sotto.app --args --report-permissions
echo "$report"
```

Once Sotto appears in the menu bar, run `cat "$report"`.

## Tests

`swift test` runs the unit tests without a microphone or model. Four additional tests run only when you opt in.

After a release build, run `./scripts/test-install.sh` to test incompatible IDs, signatures and minimum macOS versions on temporary copies. The signer test needs a certificate-signed build.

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

The preview uses the same signature and a temporary preferences suite. It runs only in screenshot mode, skips the real keyboard tap and uses a sample microphone name, synthetic meter levels and sample transcripts. ScreenCaptureKit captures individual windows from the preview process. AppKit draws the status button alone. To check one variant, run `SOTTO_SCHEME=dark SOTTO_GLASS=clear ./scripts/build.sh --screenshots`.

Run `SOTTO_PREVIEW=learning SOTTO_SCHEME=light ./scripts/build.sh --screenshots` for Settings, the menu bar mark, Undo and the list of learned spellings. Use `SOTTO_SCHEME=dark` to check dark mode. Set `SOTTO_PREVIEW=pill` to check fast dismissal, slow transcription, errors and reduced motion separately. The preview checks that one edit leaves the waveform alone, a second teaches the name and Undo removes the rule. The [learning screenshots](images/learning/) and [redesign gallery](images/redesign/) use sample text.

## Where to make a change

- [Appearance.swift](../Sources/Sotto/Appearance.swift) defines shared spacing, corner radii and glass styles. Use the system font and semantic colors. Give reading and editing areas a standard window background. The pill, setup symbol, Settings sample and Back button use the shared glass modifier.
- [Main.swift](../Sources/Sotto/Main.swift) manages the status item, transient popover and native windows. Only the active setup editor accepts test dictation. [SettingsView.swift](../Sources/Sotto/SettingsView.swift) records shortcuts while the recorder is active.
- [Corrections.swift](../Sources/SottoCore/Corrections.swift) finds whole phrases and tries the fewest neighboring words that separate a changed use from every exception. It looks up to two words each way and tries the left first on ties. If the examples conflict, Save stays disabled. Untouched words keep their spelling and punctuation.
- [EditWatch.swift](../Sources/Sotto/EditWatch.swift) attaches a ten-second Accessibility observer after the editor confirms the exact insertion. It checks the cursor and character count as edits arrive and reads the adjusted range after 1.5 seconds of quiet. It stops on a focus change, lost continuity or the next take. A caret-only confirmation can still play the paste cue.
- [Learning.swift](../Sources/SottoCore/Learning.swift) accepts a single close spelling change with a preceding word. For common words such as “the,” it requires a second neighboring word. Two different dictations have to agree within 24 hours. Sotto keeps up to 64 pending fixes in memory. A conflicting edit blocks promotion until that evidence expires. The newest 100 learned rules persist locally. The menu mark only appears on promotion. Opening and closing the menu clears it.
- [CorrectionStore.swift](../Sources/Sotto/CorrectionStore.swift) keeps manual rules separate so they take priority over learned spellings. The example sentences stay in memory. Clearing Recent or quitting discards them. A right click on a transcript lets you copy the original or apply today’s rules.
- [Recognizer.swift](../Sources/Sotto/Recognizer.swift) and [the helper](../Sources/SottoEngine/Main.swift) exchange a little-endian UInt32 then mono 16 kHz Float32 audio. A positive length counts bytes. Zero is setup. The reserved value UInt32.max opens the installed model offline and replies with empty text. Each reply is one line of JSON. Keep setup out of the dictation path.
- [Pill.swift](../Sources/Sotto/Pill.swift) owns the nonactivating panel, system material and level meter. The meter stops sampling on release. The panel hides on release. Transcription that runs past 500 ms shows dots at the listening width for at least 300 ms. Errors stay up for 2.1 seconds.
