# Dictation measurements

I tested the release builds on one Apple M4 MacBook Pro with 16 GB of memory, macOS 26.5.2, Xcode 26.6 and Swift 6.3.3. The baseline was commit 8da13c8. Both builds used the same local Parakeet v3 files and FluidAudio 0.18.8. These numbers describe this Mac and workload.

## Time after release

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

## Recording pill

Run the following with the Mac awake. It shows the real panels and feeds them identical synthetic levels, without opening a microphone. It reads the old source directly from Git.

~~~sh
./scripts/benchmark-pill.sh
~~~

I alternated five runs of each pill, allowed one second for startup, then measured process CPU time for six seconds of animation. The old waveform refreshed about 60 times per second. The new one samples at 30 Hz and changes Core Animation layers. No timer runs when the pill is hidden.

| Listening window | Old | New |
|---|---:|---:|
| Median CPU seconds over six seconds | 1.266 | 0.041 |
| Range of CPU seconds | 1.028 to 1.360 | 0.037 to 0.062 |
| Median peak resident memory | 41.4 MiB | 43.0 MiB |

The new meter used about 97% less process CPU time and 1.6 MiB more peak resident memory in this test. It doesn’t measure the GPU, WindowServer or battery use. The pill and helper tests use different processes and workloads.

## Launch

I launched each packaged executable five times in the background, alternating order. I polled NSRunningApplication every 5 ms until it reported launch complete, then sampled resident memory 400 ms later. Launch medians were 116 ms before and 110 ms after. The ranges were 99 to 120 ms and 102 to 219 ms. Median resident size was 43.4 and 43.3 MiB, respectively. This small sample doesn’t establish a startup speedup. No model loads at login.

## What a saved correction fixed

The [human speech fixture](https://github.com/FluidInference/FluidAudio/tree/7e73ea3099706a21cf06e478c4440d1e9cdd0830/Tests/FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures/Vocabulary) says “Chandra Shekhar Solanki.” Parakeet returned “Shanra Shankhar Solansky.” I gave Sotto that correction and a contrasting example. The [replay test](../Tests/SottoCoreTests/ReplayTests.swift) checks that the corrected name appears after “superintendent,” the exception stays unchanged, and every surrounding word survives. This tests one taught example. It doesn’t establish a change in general speech recognition accuracy.

The same test checks the shortcut handler, audio conversion, signed helper, insertion in a private text view, paste confirmation with sounds muted, clipboard restoration, a changed destination and Escape. The test supplies recorded speech and simulated key events. A separate routing test opened the built-in microphone and counted 50,176 frames while the output stayed at 48 kHz stereo. I didn’t test a physical Globe press into a third-party app or a connected Shure MV7 or Bluetooth headset.

~~~sh
SOTTO_MODEL_DIR="$HOME/Library/Application Support/Sotto/Parakeet-v3" SOTTO_CHECK_INPUT=1 SOTTO_CHECK_SOUNDS=1 swift test --no-parallel
~~~
