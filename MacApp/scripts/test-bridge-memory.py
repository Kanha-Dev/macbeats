#!/usr/bin/env python3
"""Bounded native-host memory soak using real framed traffic in a private home.

Run with --binary NEW and optionally --baseline OLD. Measures a live host before
EOF using public proc_pid_rusage memory counters, including compressed footprint.
No Chrome, real playback, user preferences or network operation is involved.
"""
from __future__ import annotations
import argparse
import ctypes
import json
import os
from pathlib import Path
import select
import struct
import subprocess
import tempfile
import time


class RUsageV0(ctypes.Structure):
    # SDK sys/resource.h rusage_info_v0; CPU fields deliberately remain raw and
    # are not interpreted as nanoseconds.
    _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [
        (name, ctypes.c_uint64) for name in (
            "user_time", "system_time", "package_wakeups", "interrupt_wakeups",
            "pageins", "wired_size", "resident_size", "physical_footprint",
            "start_absolute_time", "exit_absolute_time")]


def memory(pid):
    library = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
    library.proc_pid_rusage.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
    library.proc_pid_rusage.restype = ctypes.c_int
    value = RUsageV0()
    if library.proc_pid_rusage(pid, 0, ctypes.byref(value)):
        raise OSError(ctypes.get_errno(), "proc_pid_rusage")
    return {"physicalFootprintBytes": value.physical_footprint,
            "residentBytes": value.resident_size}


def exchange(process, packet):
    body = json.dumps(packet, ensure_ascii=False, allow_nan=False).encode()
    process.stdin.write(struct.pack("=I", len(body)) + body)
    process.stdin.flush()
    def exactly(count):
        data = bytearray()
        deadline = time.monotonic() + 10
        while len(data) < count:
            ready, _, _ = select.select([process.stdout], [], [], max(0, deadline-time.monotonic()))
            if not ready:
                raise AssertionError("Native response deadline exceeded")
            chunk = os.read(process.stdout.fileno(), count-len(data))
            if not chunk:
                raise AssertionError("Host ended before completing a response")
            data.extend(chunk)
        return data
    length = struct.unpack("=I", exactly(4))[0]
    assert 0 < length <= 1_000_000
    return json.loads(exactly(length))


def source(sequence):
    now = time.time()
    return {"protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 7,
            "mediaId": "test-track", "title": "夜の Tokyo — memory fixture",
            "artist": "Original test text", "album": None,
            "pageURL": "https://music.youtube.com/watch?v=test-track", "duration": 200,
            "position": 42.5, "playbackRate": 1, "paused": True, "buffering": False,
            "isAdvertisement": False, "observedAt": now, "sampledAt": now,
            "documentID": "memory-soak", "sequence": sequence,
            "event": "timeupdate", "connected": True}


def publication():
    lines = []
    for index in range(32):
        tokens = ["Original", "test", "光", "दिल", str(index)]
        begin = index * 2.0
        lines.append({"text": " ".join(tokens), "start": begin, "end": begin+2,
                      "words": [{"text": text, "start": begin+i*.4,
                                 "end": begin+(i+1)*.4} for i, text in enumerate(tokens)]})
    now = time.time()
    return {"protocolVersion": 1, "revision": "bounded-memory-soak", "mode": "macBeats",
            "mediaId": "test-track", "title": "Memory fixture", "artist": "Fixture",
            "status": "ready", "message": "Ready", "source": "Fixture", "timing": "word",
            "timingOffset": .25, "style": "Simple", "createdAt": now,
            "expiresAt": now+10, "lines": lines}


def soak(binary, workload, messages, cap, output):
    with tempfile.TemporaryDirectory(prefix="macbeats-host-memory-") as directory:
        fixture_home = Path(directory)
        env = os.environ.copy()
        env.update(CFFIXED_USER_HOME=directory)
        support = fixture_home / "Library/Application Support/VerciClone"
        process = subprocess.Popen([str(binary)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, env=env)
        points = []
        began = time.monotonic()
        sequence = 1
        completed = 0
        capped = False
        last_publication = 0.0
        try:
            assert exchange(process, source(sequence))["ok"]
            def checkpoint(count):
                time.sleep(.005)  # Host has returned to its next header read.
                value = dict(messageCount=count, elapsedSeconds=time.monotonic()-began,
                             **memory(process.pid))
                points.append(value)
                return value
            checkpoint(0)
            for count in range(1, messages+1):
                if workload == "snapshots":
                    sequence += 1
                    reply = exchange(process, source(sequence))
                    assert reply["ok"] and reply["sequence"] == sequence
                else:
                    if time.monotonic()-last_publication >= 1:
                        support.mkdir(parents=True, exist_ok=True)
                        (support/"browser-lyrics.json").write_text(
                            json.dumps(publication(), ensure_ascii=False))
                        last_publication = time.monotonic()
                    reply = exchange(process, {"type": "lyricsStatus"})
                    assert reply["ok"] and len(reply["lyricsPublication"]["lines"]) == 32
                    assert reply["lyricsPublication"]["lines"][0]["words"][2]["text"] == "光"
                completed = count
                if count % 250 == 0 or count == messages:
                    value = checkpoint(count)
                    if value["physicalFootprintBytes"] >= cap:
                        capped = True
                        break
            before_eof = checkpoint(completed)
            saved = json.loads((support/"playback.json").read_text())
            lease = support/"BridgeSessions"/(saved["nativeSessionID"]+".json")
            assert json.loads(lease.read_text())["connected"]
            process.stdin.close()
            assert process.wait(timeout=10) == 0
            assert not json.loads(lease.read_text())["connected"]
            error = process.stderr.read().decode()
            assert not error, error
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            for stream in [process.stdin, process.stdout, process.stderr]:
                stream.close()
        report = {"binary": str(binary), "pid": process.pid, "workload": workload,
                  "requestedMessages": messages, "completedMessages": completed,
                  "stoppedAtMemoryCap": capped, "capBytes": cap, "checkpointsBeforeEOF": points,
                  "finalBeforeEOF": before_eof, "growthBytes": before_eof["physicalFootprintBytes"]-
                  points[0]["physicalFootprintBytes"], "eofTombstonePassed": True,
                  "actualChromeOrPlaybackChanged": False}
        output.write_text(json.dumps(report, indent=2)+"\n")
        return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, required=True)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--messages", type=int, default=30_000)
    parser.add_argument("--cap-mib", type=int, default=256)
    args = parser.parse_args()
    if not 1000 <= args.messages <= 30_000 or not 64 <= args.cap_mib <= 512:
        parser.error("Use 1000–30000 messages and a 64–512 MiB cap")
    args.output.mkdir(parents=True, exist_ok=True)
    reports = {}
    for name, binary in [("baseline", args.baseline), ("fixed", args.binary)]:
        if binary is None:
            continue
        binary = binary.resolve()
        assert binary.is_file()
        for workload in ["snapshots", "browserPublication"]:
            key = name+"-"+workload
            value = soak(binary, workload, args.messages, args.cap_mib*1048576,
                         args.output/(key+".json"))
            reports[key] = value
            print(json.dumps({"case": key, "messages": value["completedMessages"],
                              "capReached": value["stoppedAtMemoryCap"],
                              "growthMiB": value["growthBytes"]/1048576,
                              "finalFootprintMiB": value["finalBeforeEOF"]["physicalFootprintBytes"]/1048576}), flush=True)
            if name == "fixed":
                assert not value["stoppedAtMemoryCap"] and value["completedMessages"] == args.messages
                assert value["growthBytes"] < 64*1048576, "Host retains excessive per-message memory"
    (args.output/"verification.json").write_text(json.dumps(
        {"passed": True, "reports": reports,
         "scope": "Public proc_pid_rusage physical footprint and resident counters before EOF; hermetic homes, live framed traffic, no actual Chrome or app state."}, indent=2)+"\n")


if __name__ == "__main__":
    main()
