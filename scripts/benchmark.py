#!/usr/bin/env python3
"""Compare release-to-text latency using installed Parakeet and two SottoEngine builds."""

import argparse
import json
import math
import os
from pathlib import Path
import signal
import statistics
import struct
import subprocess
import sys
import time
import wave


MODEL = Path.home() / "Library/Application Support/Sotto/Parakeet-v3"
FIXTURE = (Path(__file__).resolve().parents[1] / ".build/checkouts/FluidAudio/Tests"
           / "FluidAudioTests/ASR/Parakeet/SlidingWindow/Fixtures/02-release-readiness-19.8s.wav")
SECONDS = 3
PRELOAD = struct.pack("<I", 0xFFFFFFFF)


def audio_frame(path=FIXTURE, seconds=SECONDS, start=0):
    count = 16000 * seconds
    with wave.open(str(path), "rb") as wav:
        if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, 16000):
            raise ValueError("Expected 16 kHz mono PCM16")
        wav.setpos(start)
        samples = struct.unpack(f"<{count}h", wav.readframes(count))
    pcm = struct.pack(f"<{count}f", *(sample / 32768 for sample in samples))
    return struct.pack("<I", len(pcm)) + pcm


def request(child, frame):
    child.stdin.write(frame)
    child.stdin.flush()
    for line in child.stdout:
        try:
            reply = json.loads(line)
        except ValueError:
            continue  # FluidAudio may log to stdout.
        if isinstance(reply, dict):
            if reply.get("error") is not None:
                raise RuntimeError(reply["error"])
            if isinstance(reply.get("text"), str):
                return reply["text"]
    raise RuntimeError("Helper closed stdout before replying")


def compare_clips(helpers):
    # Use three seconds of speech per clip, stepping two seconds at a time.
    # Shift the last window back if needed so it ends inside the recording.
    windows = []
    for path in sorted(FIXTURE.parent.rglob("*.wav")):
        with wave.open(str(path), "rb") as wav:
            frames = wav.getnframes()
            for i in range(frames // 32000):
                windows.append((path, min(i * 32000, frames - SECONDS * 16000)))
    if len(set(windows)) != 40 or len(windows) != 40:
        raise SystemExit(f"Expected 40 fixture windows, found {len(windows)}")
    results = []
    for helper in helpers.values():
        with subprocess.Popen([helper, MODEL], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
            signal.alarm(120)
            try:
                results.append([request(child, audio_frame(path, start=start)) for path, start in windows])
                child.stdin.close()
                if child.wait():
                    raise subprocess.CalledProcessError(child.returncode, child.args)
            except BaseException:
                child.kill()
                raise
            finally:
                signal.alarm(0)
    for (path, start), old, new in zip(windows, *results):
        if not old.strip() or old != new:
            raise SystemExit(f"{path.name} at {start / 16000:.2f}s expected {old!r}, got {new!r}")
    print(f"Both helpers matched on {len(windows)} distinct three-second clips.")


def timeout(signum, frame):
    raise TimeoutError("Helper timed out")


def measure(helper, preload, audio):
    release = time.monotonic() + SECONDS
    time.sleep(0.250 if preload else SECONDS)
    if not preload:
        release = time.monotonic()
    with subprocess.Popen([helper, MODEL], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        signal.alarm(120)
        try:
            if preload and request(child, PRELOAD) != "":
                raise RuntimeError("Expected empty preload acknowledgement")
            # Keep the original deadline even if loading runs past release.
            remaining = release - time.monotonic()
            if remaining > 0:
                time.sleep(remaining)
                release = time.monotonic()
            cold = request(child, audio)
            cold_ms = (time.monotonic() - release) * 1000

            # The second recording uses the same process and resident model.
            time.sleep(SECONDS)
            release = time.monotonic()
            hot = request(child, audio)
            hot_ms = (time.monotonic() - release) * 1000
            child.stdin.close()
            _, status, usage = os.wait4(child.pid, 0)
            child.returncode = os.waitstatus_to_exitcode(status)
            if child.returncode:
                raise subprocess.CalledProcessError(child.returncode, child.args)
        except BaseException:
            child.kill()
            raise
        finally:
            signal.alarm(0)

    cpu_ms = (usage.ru_utime + usage.ru_stime) * 1000
    rss_mib = usage.ru_maxrss / (1048576 if sys.platform == "darwin" else 1024)
    return (cold, hot), (cold_ms, hot_ms, cpu_ms, rss_mib)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline_helper", type=Path)
    parser.add_argument("candidate_helper", type=Path)
    parser.add_argument("--runs", type=int, default=10, help="number of alternating pairs")
    parser.add_argument("--preload-both", action="store_true",
                        help="prepare both helpers during speech when both support the preload request")
    parser.add_argument("--compare-clips", action="store_true",
                        help="compare 40 different clips instead of timing repeated takes")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    if not (MODEL / ".installed").is_file():
        parser.error(f"Missing installed model at {MODEL}")
    helpers = {"baseline": args.baseline_helper.resolve(), "candidate": args.candidate_helper.resolve()}
    for helper in helpers.values():
        if not helper.is_file() or not os.access(helper, os.X_OK):
            parser.error(f"Expected an executable at {helper}")

    signal.signal(signal.SIGALRM, timeout)
    if args.compare_clips:
        return compare_clips(helpers)
    audio = audio_frame()
    results = {name: [] for name in helpers}
    expected = None
    for pair in range(args.runs):
        for name in (reversed(helpers) if pair % 2 else helpers):
            texts, metrics = measure(helpers[name], args.preload_both or name == "candidate", audio)
            if expected is None:
                expected = texts[0]
            if not expected.strip() or texts != (expected, expected):
                raise SystemExit(f"Pair {pair + 1} {name} expected {expected!r}, got {texts!r}")
            results[name].append(metrics)
            print(f"Pair {pair + 1} {name} cold {metrics[0]:.1f} ms, hot {metrics[1]:.1f} ms", flush=True)

    print(f"All {4 * args.runs} transcripts identical {expected!r}")
    print("Release to text and whole-process resources (median / nearest-rank p90)")
    for name, rows in results.items():
        print(name)
        for label, values in zip(("cold ms", "hot ms", "CPU ms", "max RSS MiB"), zip(*rows)):
            p90 = sorted(values)[math.ceil(0.9 * len(values)) - 1]
            print(f"  {label:<12} {statistics.median(values):8.1f} / {p90:8.1f}")


if __name__ == "__main__":
    main()
