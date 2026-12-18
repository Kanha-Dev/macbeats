#!/usr/bin/env python3
"""Passively measure existing playback/diagnostic JSON clocks; never control playback.

No audio, screenshots, browser APIs, cookies, or lyric bodies are read. Output
measures metadata chronology, not perceptual lyric alignment or device latency.
"""

import argparse
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import statistics
import time


def summary(values):
    if not values:
        return None
    ordered = sorted(values)
    return {"n": len(ordered), "min": round(ordered[0], 3),
            "median": round(statistics.median(ordered), 3),
            "p95": round(ordered[max(0, math.ceil(len(ordered) * .95) - 1)], 3),
            "max": round(ordered[-1], 3)}


def capture_time(sample):
    return sample.get("sampledAt") or sample.get("observedAt", 0)


def moving(sample):
    return sample.get("connected", True) and not any(sample.get(key, False)
        for key in ("paused", "buffering", "isAdvertisement"))


def collect(directory, seconds):
    rows, diagnostics, seen, diagnostic_seen = [], [], set(), set()
    started = datetime.now(timezone.utc).isoformat()
    deadline = time.monotonic() + seconds
    read_failures = 0
    while time.monotonic() < deadline:
        try:
            sample = json.loads((directory / "playback.json").read_text())
            key = (sample.get("documentID"), sample.get("sequence"), sample.get("receivedAt"))
            if key not in seen:
                seen.add(key)
                rows.append(sample)
            address = directory / "runtime-diagnostics.json"
            stamp = address.stat().st_mtime_ns
            if stamp not in diagnostic_seen:
                diagnostic_seen.add(stamp)
                diagnostics.append((stamp / 1e9, json.loads(address.read_text())))
        except (OSError, ValueError):
            read_failures += 1
        time.sleep(.02)
    intervals, source_residuals, diagnostic_residuals = [], [], []
    for previous, sample in zip(rows, rows[1:]):
        identity = lambda value: tuple(value.get(key) for key in ("mediaId", "documentID", "clockRevision", "playbackRate"))
        if identity(previous) != identity(sample):
            continue
        dt = sample.get("sampleMonotonic", 0) - previous.get("sampleMonotonic", 0)
        if dt <= 0:
            continue
        intervals.append(dt * 1000)
        if moving(previous) and moving(sample):
            source_residuals.append((sample["position"] - previous["position"] - dt * previous.get("playbackRate", 1)) * 1000)
    for stamp, diagnostic in diagnostics:
        candidates = [sample for sample in rows if sample.get("mediaId") == diagnostic.get("trackID")
                      and 0 <= stamp - capture_time(sample) <= 2 and moving(sample)]
        if not candidates or diagnostic.get("paused", True):
            continue
        sample = candidates[-1]
        predicted = sample["position"] + (stamp - capture_time(sample)) * sample.get("playbackRate", 1)
        diagnostic_residuals.append((diagnostic["position"] - predicted) * 1000)
    return {"startedAtUTC": started, "observedForSeconds": seconds, "samples": len(rows),
            "trackIds": sorted({sample.get("mediaId") or "" for sample in rows}),
            "transportMs": summary([sample.get("sampleAgeAtReceipt", 0) * 1000 for sample in rows]),
            "publicationIntervalMs": summary(intervals), "sourceClockResidualMs": summary(source_residuals),
            "diagnosticPositionResidualMs": summary(diagnostic_residuals), "diagnosticRecords": len(diagnostics),
            "revisions": sorted({sample.get("clockRevision", -1) for sample in rows}),
            "pausedSamples": sum(sample.get("paused", False) for sample in rows),
            "bufferingSamples": sum(sample.get("buffering", False) for sample in rows),
            "readFailures": read_failures,
            "scope": "Passive playback.json and runtime-diagnostics.json metadata reads only; no playback changes.",
            "limitations": "Metadata clock agreement does not establish sung-word accuracy, lyric timestamp correctness, audio-device latency, or render/display latency. Diagnostic file mtime includes its write delay."}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=float, default=12)
    parser.add_argument("--directory", type=Path, default=Path.home() / "Library/Application Support/VerciClone")
    parser.add_argument("--output", type=Path)
    arguments = parser.parse_args()
    if not 0 < arguments.seconds <= 60:
        parser.error("--seconds must be greater than zero and at most 60")
    report = json.dumps(collect(arguments.directory, arguments.seconds), indent=2)
    if arguments.output:
        arguments.output.write_text(report + "\n")
    print(report)
