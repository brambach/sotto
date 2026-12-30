# What I’d build next

Sotto learns from repeated spelling fixes in your editor. You can still teach it exceptions in Recent. The recording pill disappears on release and shows progress if transcription takes more than half a second.

## Priorities

These are estimates for the current Swift app. Daily use comes first, then speed or accuracy. Scores run from 1 to 5. A higher feasibility score means less risk. The last score reflects how easy it is for a new contributor to take a piece. Effort covers implementation and tests on a Mac.

| Rank | Work | Daily use | Speed or accuracy | Feasibility | Contributors | Impact | Effort |
|---|---|---:|---:|---:|---:|---|---|
| Shipped | Learn repeated edits and let you undo a spelling | 5 | 5 | 3 | 4 | High | Medium |
| Shipped | Learn spelling from examples and exceptions | 5 | 5 | 4 | 5 | High | Medium |
| Shipped | Load during speech and retry a stopped helper once | 5 | 5 | 5 | 4 | High | Small |
| Shipped | Lighter recording pill and verified paste feedback | 5 | 4 | 5 | 4 | High | Medium |
| 1 | Measure and protect the first word | 5 | 5 | 4 | 5 | High | Medium |
| 2 | Verify paste and clipboard restoration in more editors | 5 | 4 | 4 | 5 | High | Medium |
| 3 | Learn alternate pronunciations of a saved name | 4 | 5 | 3 | 5 | High | Medium |
| 4 | Reuse completed audio windows on long takes | 4 | 5 | 3 | 4 | High | Large |
| 5 | Join consecutive takes without an extra period | 4 | 4 | 3 | 4 | Medium | Medium |
| 6 | Let people try a second offline speech engine | 3 | 4 | 3 | 5 | Medium | Large |
| 7 | Speak an exact identifier from a selection | 3 | 4 | 3 | 4 | Medium | Medium |
| 8 | Optional spoken lists and snippets | 3 | 3 | 5 | 5 | Medium | Small |
| 9 | Live draft in the pill | 3 | 2 | 3 | 4 | Medium | Large |
| 10 | Put the pill near the caret | 2 | 1 | 3 | 5 | Low | Medium |

1. **First word.** Measure key down to first nonempty mic buffer with a built-in mic and a Shure MV7. Compare after sleep and with a slow editor. Move blocking Accessibility calls off the critical path while preserving the original field. A quick Globe chord still has to cancel.
2. **Paste.** Test TextEdit, Safari, Chromium, VS Code, Terminal and remote desktops. Track when each editor reads the clipboard. An unconfirmed paste must never trigger an automatic second paste. [Handy’s clipboard issue](https://github.com/cjpais/Handy/issues/502) is a useful set of failure cases.
3. **Names.** Let users add a second mishearing to a rule. Compare exact matches with FluidAudio’s decoder vocabulary on human speech. Test names against ordinary words like “rose” and “will.” Keep the original text available.
4. **Long takes.** Try FluidAudio’s batch window cache after the first complete window. Keep only per-recording state. Require identical final transcripts, bounded memory and less time after release on 30-second, two-minute and ten-minute recordings.
5. **Joining takes.** Try an explicit join with space, comma or paragraph break. Only edit a previous insertion if the same field, text and caret can still be verified.
6. **Engines.** Start with a shared audio fixture and a second helper behind the existing pipe. Keep language coverage, installation, licensing, cancellation and memory release visible in review. Don’t load two models on launch.
7. **Identifiers.** Let someone explicitly capture a selected symbol for one utterance. Keep secure fields, background app text and clipboard history out of it.
8. **Lists and snippets.** Start with an opt-in “checklist” followed by two items separated by “next item.” Test malformed commands, ordinary speech, punctuation and language variants. Snippets should insert plain text and never run code.
9. **Live drafts.** Test a streaming model against bounded repeated decoding. Measure energy and text revisions while speaking. Offer a way to hide private text. Final paste still needs the full recording.
10. **Caret placement.** Collect examples of editors that report usable caret bounds on multiple displays. Keep the current bottom position when the editor can’t supply them.

## What other dictation apps cover

[Wispr Flow](https://docs.wisprflow.ai/articles/4052411709-teach-flow-your-words-with-the-dictionary) learns words and supports literal corrections. [Superwhisper](https://superwhisper.com/docs/get-started/interface-vocabulary) offers replacements and can [reprocess a recording](https://superwhisper.com/docs/get-started/history). [MacWhisper](https://docs.macwhisper.com/article/37-find-and-replace-in-transcriptions) has global replacements. [VoiceInk](https://tryvoiceink.com/docs/auto-learn-dictionary) detects edits and suggests dictionary entries. [Handy](https://handy.computer/docs/advanced) matches custom words by sound.

I couldn’t find a documented way in those five apps to check and uncheck individual uses in Recent and see the shortest neighboring words that separate them before saving. That’s the part to preserve. A user should be able to teach “call Rose” while keeping “bring a rose” in the same sentence.

## Speech engines to test

- **Keep [Parakeet TDT v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) as the default.** The installed Core ML model detects 25 European languages. The [local measurements](docs/measurements.md) use this engine only.
- **Try [Nemotron Labs Unified](https://huggingface.co/FluidInference/nemotron-labs-unified-asr-0.6b-coreml) for streaming.** One checkpoint supports offline and streaming recognition in 25 languages. Verify the Core ML conversion, latency and language coverage on Sotto’s clips before changing downloads. [Parakeet Unified](https://huggingface.co/nvidia/parakeet-unified-en-0.6b) is an English baseline.
- **Test [Apple SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/) for live captions.** It can report tentative words. Check [asset availability](https://developer.apple.com/documentation/speech/assetinventory) for the requested locale first.
- **Compare [Whisper large-v3 and turbo](https://github.com/openai/whisper) for other languages.** Turbo cuts decoder work. Measure memory, short utterances and names in the languages people request.
- **Check [Moonshine](https://github.com/moonshine-ai/moonshine) for small streaming models** and [Voxtral Realtime](https://huggingface.co/mistralai/Voxtral-Mini-4B-Realtime-2602) for multilingual streaming. Check each model’s license, memory use and Mac runtime before shipping it.

## First contributions

Add a failing example to [CorrectionTests.swift](Tests/SottoCoreTests/CorrectionTests.swift). Include a sentence where the same spelling must stay untouched. For speech or paste work, see [development notes](docs/development.md). Use synthetic or redistributable speech and leave private recordings out of issues.
