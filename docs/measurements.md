# Dictation measurements

I tested the release builds on one Apple M4 MacBook Pro with 16 GB of memory, macOS 26.5.2, Xcode 26.6 and Swift 6.3.3. All builds used the same local Parakeet v3 files and FluidAudio 0.18.8. These numbers describe this Mac and workload.

## Redesign at c9a0d08 compared with c707212

I built the original helper in a local archive of `c707212` and alternated ten pairs with the redesigned build. Both helpers started loading the model 250 ms into the same three-second recording. All 40 transcripts matched. This measures the helper’s reply, including any unfinished loading at release. It excludes microphone capture, text cleanup and pasting.

| Release to helper reply | Original median | Redesign median | Original p90 | Redesign p90 |
|---|---:|---:|---:|---:|
| First take with a fresh process | 96.7 ms | 96.3 ms | 100.7 ms | 97.2 ms |
| Next take with the model loaded | 85.0 ms | 84.6 ms | 87.6 ms | 89.2 ms |

Median helper CPU time over both takes went from 335.2 to 344.5 ms. Median peak resident memory was 76.1 MiB for both. One recording can catch a change in output on that sample. It can’t establish general recognition accuracy.

~~~sh
mkdir -p .build/reference
git archive c707212 | tar -x -C .build/reference
(cd .build/reference && ./scripts/build.sh)
./scripts/build.sh
python3 scripts/benchmark.py .build/reference/dist/Sotto.app/Contents/Helpers/SottoEngine dist/Sotto.app/Contents/Helpers/SottoEngine --preload-both --runs 10
~~~

### Recording indicator

The [pill benchmark](../scripts/benchmark-pill.sh) builds the original indicator directly from `c707212` and the current one from the working tree. It alternates five pairs of real panels with synthetic microphone levels. Keep the display awake throughout. Each process gets one second to start, then records CPU time for six seconds. The script also reports CPU time since launch and for the last five seconds of the same sample.

~~~sh
caffeinate -di ./scripts/benchmark-pill.sh
~~~

| Process measurement | Original | Redesign |
|---|---:|---:|
| Median CPU seconds over six seconds | 0.041355 | 0.036824 |
| Range of CPU seconds | 0.036368 to 0.045827 | 0.035088 to 0.038548 |
| Median meter updates | 187 | 185 |
| Median CPU seconds over the last five seconds | 0.034068 | 0.030101 |
| Median CPU seconds including launch | 0.212363 | 0.223658 |
| Median peak resident memory | 43.0 MiB | 42.1 MiB |

An earlier version animated the glass as recording began. Some runs used as much as 0.124 CPU seconds in the six-second sample. I counted extra layout passes in the hosting view during that transition. The final indicator appears at its listening size immediately and animates later changes of state. Listening CPU stayed near the original level. Including process launch added about 11 ms of CPU time at the median. The app reuses its panel between recordings. These measurements exclude WindowServer, GPU work and battery use.

### Tests

The default run passed 43 tests and skipped four opt-in checks. With the local model, mic and sound tests enabled, all 47 passed. Automatic chose the built-in microphone. The final run counted 50,176 frames, and the speakers stayed at 48 kHz stereo. The speech replay checked a taught name, the exception, paste confirmation, clipboard restoration, a changed destination and Escape in a private editor. I didn’t test a physical Globe press in another app or a connected Shure MV7 or Bluetooth headset.

~~~sh
swift test
SOTTO_MODEL_DIR="$HOME/Library/Application Support/Sotto/Parakeet-v3" SOTTO_CHECK_INPUT=1 SOTTO_CHECK_SOUNDS=1 swift test --no-parallel
~~~

## Earlier comparison of c707212 with 8da13c8

### Time after release

I used the first three seconds of FluidAudio’s 02-release-readiness recording, converted to 16 kHz mono Float32. The script alternated build order across ten pairs. Each new helper handled one simulated three-second recording, then another after a three-second pause. The old build started the helper at release. The new one asked it to load local files 250 ms into the first recording. Both waited for release to send audio.

| Release to helper reply | Old median | New median | Old p90 | New p90 |
|---|---:|---:|---:|---:|
| First take with a fresh process | 196.6 ms | 96.3 ms | 208.2 ms | 97.9 ms |
| Next take with the model loaded | 85.3 ms | 85.5 ms | 86.9 ms | 88.2 ms |

All 40 transcripts matched. The first take saved 100.3 ms at the median. Warm latency barely changed. The helper used more CPU time over the two takes, 341.3 ms versus 280.8 ms. Its median peak resident memory went from 77.4 to 76.2 MiB. These figures exclude the menu app, mic, optional cleanup, clipboard work and receiving editor. A fresh helper can still benefit from system file caches. A short recording that ends before preparation finishes won’t get the full benefit.

To repeat the test, keep a copy of the baseline helper before rebuilding. Run this from the repository root with Python 3 and the local model installed.

~~~sh
./scripts/build.sh
python3 scripts/benchmark.py /path/to/baseline/SottoEngine dist/Sotto.app/Contents/Helpers/SottoEngine --runs 10
~~~

### Recording pill

These earlier numbers came from the [script at c707212](https://github.com/brambach/sotto/blob/c707212/scripts/benchmark-pill.sh), which used `8da13c8` as its baseline.

I alternated five runs of each pill, allowed one second for startup, then measured process CPU time for six seconds of animation. The old waveform refreshed about 60 times per second. The new one samples at 30 Hz and changes Core Animation layers. No timer runs when the pill is hidden.

| Listening window | Old | New |
|---|---:|---:|
| Median CPU seconds over six seconds | 1.266 | 0.041 |
| Range of CPU seconds | 1.028 to 1.360 | 0.037 to 0.062 |
| Median peak resident memory | 41.4 MiB | 43.0 MiB |

The new meter used about 97% less process CPU time and 1.6 MiB more peak resident memory in this test. It doesn’t measure the GPU, WindowServer or battery use. The pill and helper tests use different processes and workloads.

### Launch

I launched each packaged executable five times in the background, alternating order. I polled NSRunningApplication every 5 ms until it reported launch complete, then sampled resident memory 400 ms later. Launch medians were 116 ms before and 110 ms after. The ranges were 99 to 120 ms and 102 to 219 ms. Median resident size was 43.4 and 43.3 MiB, respectively. This small sample doesn’t establish a startup speedup. No model loads at login.

### What a saved correction fixed

The [human speech fixture](https://github.com/FluidInference/FluidAudio/tree/7e73ea3099706a21cf06e478c4440d1e9cdd0830/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures/Vocabulary) says “Chandra Shekhar Solanki.” Parakeet returned “Shanra Shankhar Solansky.” I gave Sotto that correction and a contrasting example. The [replay test](../Tests/SottoCoreTests/ReplayTests.swift) checks that the corrected name appears after “superintendent,” the exception stays unchanged, and every surrounding word survives. This tests one taught example. It doesn’t establish a change in general speech recognition accuracy.

The same test checks the shortcut handler, audio conversion, signed helper, insertion in a private text view, paste confirmation with sounds muted, clipboard restoration, a changed destination and Escape. The test supplies recorded speech and simulated key events. A separate routing test opened the built-in microphone and counted 50,176 frames while the output stayed at 48 kHz stereo. I didn’t test a physical Globe press into a third-party app or a connected Shure MV7 or Bluetooth headset.

~~~sh
SOTTO_MODEL_DIR="$HOME/Library/Application Support/Sotto/Parakeet-v3" SOTTO_CHECK_INPUT=1 SOTTO_CHECK_SOUNDS=1 swift test --no-parallel
~~~
