#!/usr/bin/env python3
"""Exercise the compiled native host using Chrome's actual framing protocol.

Usage: python3 scripts/test-bridge.py --binary .build/debug/VerciBridge
All snapshots are isolated with macOS's CFFIXED_USER_HOME in temporary folders.
The user's actual playback state and Chrome configuration are never changed.
"""

import argparse
import ctypes
import json
import os
from pathlib import Path
import select
import struct
import subprocess
import sys
import tempfile
import time
import unittest
import uuid


def frame(message):
    payload = message if isinstance(message, bytes) else json.dumps(message, allow_nan=False).encode()
    return struct.pack("=I", len(payload)) + payload


def decode_frames(data):
    messages = []
    while data:
        if len(data) < 4:
            raise AssertionError("Native host returned a truncated frame prefix")
        length = struct.unpack("=I", data[:4])[0]
        if len(data) < length + 4:
            raise AssertionError("Native host returned a truncated frame body")
        messages.append(json.loads(data[4:4 + length]))
        data = data[4 + length:]
    return messages


def expected_reply(**fields):
    return {**fields, "playbackPreference": {"preferredService": "automatic"}}


def snapshot(**overrides):
    value = {
        "protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 7,
        "mediaId": "test-track", "title": "Bridge integration test", "artist": "Test artist",
        "album": None, "artworkURL": "https://lh3.googleusercontent.com/test-artwork",
        "pageURL": "https://music.youtube.com/watch?v=test-track", "duration": 200,
        "position": 42.5, "playbackRate": 1, "paused": False, "buffering": False,
        "isAdvertisement": False, "observedAt": time.time(), "sequence": 13,
        "event": "seeked", "connected": True,
    }
    value.update(overrides)
    return value


class RUsageInfoV0(ctypes.Structure):
    # Public macOS SDK sys/resource.h, RUSAGE_INFO_V0: UUID then ten uint64_t
    # fields. Physical footprint includes compressed process memory; RSS alone
    # can hide an autorelease leak when macOS compresses its older allocations.
    _fields_ = [("ri_uuid", ctypes.c_uint8 * 16)] + [
        (name, ctypes.c_uint64) for name in (
            "ri_user_time", "ri_system_time", "ri_pkg_idle_wkups",
            "ri_interrupt_wkups", "ri_pageins", "ri_wired_size",
            "ri_resident_size", "ri_phys_footprint", "ri_proc_start_abstime",
            "ri_proc_exit_abstime")]


class NativeHostTests(unittest.TestCase):
    binary = None
    include_long_paused_expiry = False

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="verci-bridge-test-")
        self.addCleanup(self.directory.cleanup)
        self.environment = os.environ.copy()
        self.environment["CFFIXED_USER_HOME"] = self.directory.name
        self.destination = Path(self.directory.name) / "Library/Application Support/VerciClone/playback.json"

    def run_host(self, raw):
        result = subprocess.run([str(self.binary)], input=raw, capture_output=True,
                                timeout=5, env=self.environment, check=False)
        return result, decode_frames(result.stdout)

    def start_host(self):
        process = subprocess.Popen([str(self.binary)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, env=self.environment)

        def cleanup():
            if not process.stdin.closed:
                process.stdin.close()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
            process.stdout.close()
            process.stderr.close()

        self.addCleanup(cleanup)
        return process

    def exchange(self, process, message):
        process.stdin.write(frame(message))
        process.stdin.flush()

        def read_exactly(length):
            result = b""
            deadline = time.monotonic() + 5
            while len(result) < length:
                ready, _, _ = select.select([process.stdout], [], [], max(0, deadline - time.monotonic()))
                self.assertTrue(ready, "Timed out waiting for native reply")
                chunk = os.read(process.stdout.fileno(), length - len(result))
                self.assertTrue(chunk, "Native host closed before completing its reply")
                result += chunk
            return result

        length = struct.unpack("=I", read_exactly(4))[0]
        return json.loads(read_exactly(length))

    def lease_path(self, stored=None):
        stored = stored or json.loads(self.destination.read_text())
        return self.destination.parent / "BridgeSessions" / (stored["nativeSessionID"] + ".json")

    def test_message_lifetime_keeps_owned_state_across_complete_frames(self):
        process = self.start_host()
        for sequence in range(200, 236):
            source = snapshot(sequence=sequence, documentID="message-lifetime",
                              paused=True, title="夜の Tokyo — दिल और शब्द")
            self.assertTrue(self.exchange(process, source)["ok"])
            self.assertEqual(self.exchange(process, b'{"malformed":'),
                             expected_reply(ok=False, error="invalid-playback-snapshot"))
            publication = self.lyrics_file(revision=f"lifetime-{sequence}")
            self.assertEqual(self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"],
                             publication)
            self.assertEqual(self.exchange(process, self.keepalive(source)),
                             expected_reply(ok=True, pausedKeepaliveAcknowledged=sequence))
        saved = json.loads(self.destination.read_text())
        self.assertEqual(saved["sequence"], 235)
        self.assertEqual(saved["title"], source["title"])
        self.assertTrue(json.loads(self.lease_path(saved).read_text())["connected"])
        process.stdin.close()
        self.assertEqual(process.wait(timeout=5), 0)
        self.assertFalse(json.loads(self.lease_path(saved).read_text())["connected"])

    @unittest.skipUnless(sys.platform == "darwin", "Uses macOS public native-host memory counters")
    def test_snapshot_memory_remains_bounded_before_eof(self):
        self.assertEqual(ctypes.sizeof(RUsageInfoV0), 96)
        self.assertEqual(RUsageInfoV0.ri_phys_footprint.offset, 72)
        library = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
        library.proc_pid_rusage.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_void_p]
        library.proc_pid_rusage.restype = ctypes.c_int
        process = self.start_host()
        deadline = time.monotonic() + 20
        warmup, measured = 64, 896

        def publish(sequence):
            self.assertLess(time.monotonic(), deadline, "Native-host memory regression exceeded 20 seconds")
            reply = self.exchange(process, snapshot(sequence=sequence, documentID="bounded-memory",
                event="timeupdate", paused=True, title="夜の Tokyo — bounded memory"))
            self.assertEqual(reply, expected_reply(ok=True, sequence=sequence))

        def footprint():
            self.assertIsNone(process.poll(), "Measure a live host before EOF, not reclaimed process memory")
            value = RUsageInfoV0()
            if library.proc_pid_rusage(process.pid, 0, ctypes.byref(value)):
                error = ctypes.get_errno()
                raise OSError(error, os.strerror(error))
            self.assertGreater(value.ri_phys_footprint, 0)
            self.assertGreater(value.ri_proc_start_abstime, 0)
            self.assertEqual(value.ri_proc_exit_abstime, 0)
            return value.ri_phys_footprint

        # Warm Foundation/file handling once. Keep stdin open throughout every
        # measurement: EOF would drain the process and conceal a message leak.
        for sequence in range(1, warmup + 1):
            publish(sequence)
        before = footprint()
        samples = []
        for count in range(1, measured + 1):
            publish(warmup + count)
            if count % 224 == 0:
                samples.append(footprint())
        growth = max(samples) - before
        limit = 12 * 1_024 * 1_024
        self.assertLessEqual(growth, limit,
            f"Native host retained {growth / 1_048_576:.2f} MiB across {measured} small snapshots before EOF "
            f"(limit 12 MiB; baseline {before}; samples {samples}). Message temporaries must retire per frame.")
        saved = json.loads(self.destination.read_text())
        self.assertEqual(saved["sequence"], warmup + measured)
        self.assertTrue(json.loads(self.lease_path(saved).read_text())["connected"])
        print(f"Native-host live footprint: {before / 1_048_576:.2f} MiB warmed; "
              f"max growth {growth / 1_048_576:.2f} MiB over {measured} snapshots; limit 12 MiB")
        process.stdin.close()
        self.assertEqual(process.wait(timeout=5), 0)
        self.assertFalse(json.loads(self.lease_path(saved).read_text())["connected"])

    @staticmethod
    def keepalive(source, **overrides):
        value = {"type": "pausedKeepalive", "tabId": source["tabId"],
                 "documentID": source.get("documentID", ""), "sequence": source["sequence"],
                 "publishedAt": time.time()}
        value.update(overrides)
        return value

    def test_valid_snapshot_preserves_fields_and_adds_native_timestamp(self):
        message = snapshot(extensionExtra={"kept": True}, receivedAt=0)
        before = time.time()
        result, replies = self.run_host(frame(message))
        after = time.time()
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies, [expected_reply(ok=True, sequence=13)])
        written = json.loads(self.destination.read_text())
        self.assertGreaterEqual(written["receivedAt"], before)
        self.assertLessEqual(written["receivedAt"], after)
        self.assertGreater(written["receivedUptime"], 0)
        self.assertGreaterEqual(written["sampleAgeAtReceipt"], 0)
        self.assertLess(written["sampleAgeAtReceipt"], 1)
        self.assertEqual(str(uuid.UUID(written["nativeSessionID"])), written["nativeSessionID"].lower())
        native_fields = {"receivedAt", "receivedUptime", "sampleAgeAtReceipt", "nativeSessionID"}
        self.assertEqual({k: v for k, v in written.items() if k not in native_fields},
                         {k: v for k, v in message.items() if k != "receivedAt"})

    @staticmethod
    def native_lyrics(source, **overrides):
        packet = {"type": "nativeYouTubeLyrics", "protocolVersion": 1, "mediaId": source["mediaId"],
                  "tabId": source["tabId"], "documentID": source["documentID"], "sourceSequence": source["sequence"],
                  "capturedAt": time.time(), "publishedAt": time.time(), "revision": "fixture-native",
                  "status": "timed", "source": "YouTube Music", "lines": [
                      {"text": "Original test phrase", "startMilliseconds": 1200, "endMilliseconds": 2400},
                      {"text": "Second original phrase", "startMilliseconds": 4000, "endMilliseconds": 5100}]}
        packet.update(overrides)
        return packet

    def test_native_lyrics_exact_binding_and_source_clock_preservation(self):
        process = self.start_host()
        source = snapshot(documentID="native-doc")
        packet = self.native_lyrics(source)
        self.assertFalse(self.exchange(process, packet)["ok"])
        self.assertTrue(self.exchange(process, source)["ok"])
        original, mtime = self.destination.read_bytes(), self.destination.stat().st_mtime_ns
        self.assertTrue(self.exchange(process, dict(packet, nativeSessionID="forged", receivedAt=0))["ok"])
        native_path = self.destination.parent / "native-youtube-lyrics.json"
        native = json.loads(native_path.read_text())
        self.assertEqual(native["nativeSessionID"], json.loads(original)["nativeSessionID"])
        self.assertGreater(native["receivedAt"], 0)
        self.assertEqual(native["lines"][0]["endMilliseconds"], 2400)
        for change in [{"tabId": 8}, {"mediaId": "cover"}, {"documentID": "other"}, {"sourceSequence": 12},
                       {"sourceSequence": 14}, {"publishedAt": time.time()-6}, {"capturedAt": time.time()+2},
                       {"status": "untimed"}, {"lines": [{"text": "Original", "startMilliseconds": 3, "endMilliseconds": 3}]}]:
            self.assertFalse(self.exchange(process, dict(packet, **change))["ok"], change)
        self.assertEqual(self.destination.read_bytes(), original)
        self.assertEqual(self.destination.stat().st_mtime_ns, mtime)
        self.assertTrue(self.exchange(process, self.native_lyrics(source, status="untimed", lines=[]))["ok"])
        self.assertEqual(json.loads(native_path.read_text())["status"], "untimed")
        self.assertTrue(self.exchange(process, snapshot(documentID="native-doc", sequence=14, mediaId="other"))["ok"])
        self.assertFalse(native_path.exists())
        self.assertTrue(self.exchange(process, snapshot(documentID="native-doc", sequence=15))["ok"])
        self.assertFalse(self.exchange(process, packet)["ok"], "A→B→A must not reuse old A response")

    def test_native_lyrics_paused_lease_ads_disconnect_and_eof(self):
        process = self.start_host()
        source = snapshot(documentID="native-doc", paused=True, sampledAt=time.time()-4.8)
        self.assertTrue(self.exchange(process, source)["ok"])
        original = self.destination.read_bytes()
        time.sleep(.25)
        self.assertTrue(self.exchange(process, self.keepalive(source))["ok"])
        self.assertTrue(self.exchange(process, self.native_lyrics(source))["ok"])
        self.assertEqual(self.destination.read_bytes(), original)
        native_path = self.destination.parent / "native-youtube-lyrics.json"
        ad = snapshot(documentID="native-doc", sequence=14, isAdvertisement=True, paused=True)
        self.assertTrue(self.exchange(process, ad)["ok"])
        self.assertFalse(native_path.exists())
        self.assertFalse(self.exchange(process, self.native_lyrics(ad))["ok"])
        source = snapshot(documentID="native-doc", sequence=15, paused=True)
        self.assertTrue(self.exchange(process, source)["ok"])
        self.assertTrue(self.exchange(process, self.native_lyrics(source))["ok"])
        self.assertTrue(self.exchange(process, dict(source, sequence=16, connected=False))["ok"])
        self.assertFalse(native_path.exists())
        source = snapshot(documentID="native-doc", sequence=17, paused=True)
        self.assertTrue(self.exchange(process, source)["ok"])
        self.assertTrue(self.exchange(process, self.native_lyrics(source))["ok"])
        process.stdin.close(); process.wait(timeout=5)
        self.assertTrue(native_path.exists(), "EOF uses a session tombstone without risking newer-host cue deletion")
        self.assertFalse(json.loads(self.lease_path().read_text())["connected"])

    def test_native_plain_japanese_attribution_roundtrip_and_untimed_publication(self):
        process = self.start_host()
        source = snapshot(documentID="japanese-native", paused=True)
        self.assertTrue(self.exchange(process, source)["ok"])
        original = self.destination.read_bytes()
        text = ["青い風と Tokyo の朝", "", "「明日へ」走ろう、君と！"]
        packet = self.native_lyrics(source, status="untimed", lines=[], plainLines=text, attribution="Source: LyricFind", nativeSessionID="forged")
        self.assertTrue(self.exchange(process, packet)["ok"])
        native_path = self.destination.parent / "native-youtube-lyrics.json"
        saved = json.loads(native_path.read_text())
        self.assertEqual(saved["plainLines"], text)
        self.assertEqual(saved["attribution"], "Source: LyricFind")
        self.assertEqual(saved["nativeSessionID"], json.loads(original)["nativeSessionID"])
        self.assertEqual(self.destination.read_bytes(), original)
        for change in [{"plainLines": ["x"*2001]}, {"plainLines": ["bad\u0000text"]}, {"attribution": "x"*257}, {"status": "timed"}, {"documentID": "old"}, {"sourceSequence": 12}]:
            self.assertFalse(self.exchange(process, dict(packet, **change))["ok"])
        lines = [{"text": line, "start": 0, "end": 0, "words": []} for line in text]
        publication = self.lyrics_file(timing="untimed", source="YouTube Music · Source: LyricFind", style="Naruto", designIteration=5, lines=lines)
        self.assertEqual(self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"], publication)
        self.lyrics_file(timing="untimed", lines=[{"text": "原文", "start": 1, "end": 2, "words": []}], revision="fabricated-untimed-cue")
        self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        self.assertTrue(self.exchange(process, snapshot(documentID="japanese-native", paused=True, sequence=14, isAdvertisement=True))["ok"])
        self.assertFalse(native_path.exists())
        self.assertFalse(self.exchange(process, dict(packet, sourceSequence=14))["ok"])

    def test_browser_preference_optional_style_whitelist_and_native_line_publication(self):
        process = self.start_host()
        self.assertTrue(self.exchange(process, snapshot(documentID="style-document"))["ok"])
        preference = {"type": "lyricsPreference", "id": "native-style", "mode": "macBeats", "style": "Simple", "createdAt": time.time(), "tabId": 7}
        self.assertTrue(self.exchange(process, preference)["ok"])
        path = self.destination.parent / "browser-lyrics-preference.json"
        self.assertEqual(json.loads(path.read_text())["style"], "Simple")
        for old, current in [("Cutout", "Sunflower"), ("Neon Sign", "Spider-Verse"), ("Cinema", "Sharks"), ("After Hours", "Naruto"), ("Waveform", "Michael Jackson"), ("Stacked Type", "Punk Rocker"), ("Fisheye", "Visual"), ("Orbit", "Constellation"), ("Ripple", "Ribbon"), ("Cascade", "Ribbon"), ("JJK", "Visual")]:
            self.assertTrue(self.exchange(process, dict(preference, style=old))["ok"])
            self.assertEqual(json.loads(path.read_text())["style"], current)
            value = self.lyrics_file(revision="migration-"+current, style=old)
            forwarded = self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"]
            self.assertEqual(forwarded["style"], current)
            self.assertEqual(forwarded["lines"], value["lines"])
        for refinement in [1, 5, 10]:
            value = self.lyrics_file(style="Punk Rocker", styleRefinement=refinement, revision=f"refinement-{refinement}")
            self.assertEqual(self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"], value)
        for refinement in [0, 11, 1.5, "10"]:
            self.lyrics_file(styleRefinement=refinement, revision="invalid-refinement")
            self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        for refinement in [1, 5, 10]:
            value = self.lyrics_file(style="Divide Ink", sceneRefinement=refinement, revision=f"scene-{refinement}")
            self.assertEqual(self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"], value)
        for refinement in [0, 11, 1.5, "10", True]:
            self.lyrics_file(sceneRefinement=refinement, revision="invalid-scene")
            self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        for refinement in [1, 5, 10]:
            value = self.lyrics_file(style="Divide Ink", wordArtRefinement=refinement, revision=f"word-art-{refinement}")
            self.assertEqual(self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"], value)
        for refinement in [0, 11, 1.5, "10", True]:
            self.lyrics_file(wordArtRefinement=refinement, revision="invalid-word-art")
            self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        self.lyrics_file(revision="unknown-style", style="Unknown")
        self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        self.assertTrue(self.exchange(process, preference)["ok"])
        publication = self.lyrics_file(timing="line", style="Simple", palette=["#ff3399", "#4488ff", "#eeeeee"])
        reply = self.exchange(process, {"type": "lyricsStatus"})
        self.assertEqual(reply["lyricsPublication"], publication)
        self.assertFalse(self.exchange(process, dict(preference, style="Unknown"))["ok"])
        self.assertEqual(json.loads(path.read_text())["style"], "Simple")

    def test_native_session_and_lease_fields_cannot_be_supplied_by_page(self):
        message = snapshot(nativeSessionID="page-chosen-session", nativeConnectionClosed=False,
                           pausedLeaseReceivedAt=time.time(), pausedLeaseReceivedUptime=99999,
                           pausedLeasePublishedAt=time.time(), pausedKeepaliveAcknowledged=13,
                           lease={"connected": True}, extensionExtra={"kept": True})
        result, replies = self.run_host(frame(message))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertTrue(replies[0]["ok"])
        stored = json.loads(self.destination.read_text())
        self.assertNotEqual(stored["nativeSessionID"], message["nativeSessionID"])
        self.assertEqual(stored["extensionExtra"], {"kept": True})
        self.assertNotIn("nativeConnectionClosed", stored)
        self.assertFalse(any("lease" in key.lower() or key.lower().startswith("pausedkeepalive") for key in stored))

    def test_repeated_paused_leases_preserve_source_and_all_receipt_fields(self):
        source = snapshot(paused=True, documentID="paused-document", sampledAt=time.time() - 4.8,
                          sampleMonotonic=50, clockRevision=2)
        process = self.start_host()
        self.assertTrue(self.exchange(process, source)["ok"])
        original = self.destination.read_bytes()
        original_modified = self.destination.stat().st_mtime_ns
        lease_path = self.lease_path()
        previous = json.loads(lease_path.read_text())
        for _ in range(3):
            time.sleep(0.1)
            packet = self.keepalive(source)
            self.assertEqual(self.exchange(process, packet), expected_reply(ok=True, pausedKeepaliveAcknowledged=13))
            lease = json.loads(lease_path.read_text())
            self.assertEqual(set(lease), {"sessionID", "tabId", "documentID", "sequence", "connected",
                                         "publishedAt", "receivedAt", "receivedUptime"})
            self.assertTrue(lease["connected"])
            self.assertEqual(lease["publishedAt"], packet["publishedAt"])
            self.assertEqual((lease["tabId"], lease["documentID"], lease["sequence"]), (7, "paused-document", 13))
            self.assertGreater(lease["receivedAt"], previous["receivedAt"])
            self.assertGreater(lease["receivedUptime"], previous["receivedUptime"])
            self.assertEqual(self.destination.read_bytes(), original)
            self.assertEqual(self.destination.stat().st_mtime_ns, original_modified)
            previous = lease

    def test_paused_lease_rejects_no_source_and_invalid_or_stale_tuple(self):
        process = self.start_host()
        source = snapshot(paused=True, documentID="paused-document")
        self.assertFalse(self.exchange(process, self.keepalive(source))["ok"])
        self.assertFalse(self.destination.exists())
        self.assertTrue(self.exchange(process, source)["ok"])
        lease_path = self.lease_path()
        lease = lease_path.read_bytes()
        for overrides in [{"tabId": 8}, {"documentID": "other"}, {"sequence": 12}, {"sequence": 14},
                          {"documentID": ""}, {"documentID": None}, {"publishedAt": time.time() + 2},
                          {"publishedAt": time.time() - 5.1}, {"publishedAt": "not-a-date"}, {"sequence": True}]:
            with self.subTest(overrides=overrides):
                self.assertFalse(self.exchange(process, self.keepalive(source, **overrides))["ok"])
                self.assertEqual(lease_path.read_bytes(), lease)

    def test_paused_lease_only_matches_latest_accepted_source(self):
        process = self.start_host()
        first = snapshot(paused=True, documentID="paused-document", sequence=30)
        second = snapshot(paused=True, documentID="paused-document", sequence=31)
        self.assertTrue(self.exchange(process, first)["ok"])
        self.assertTrue(self.exchange(process, second)["ok"])
        original = self.destination.read_bytes()
        self.assertFalse(self.exchange(process, self.keepalive(first))["ok"])
        self.assertTrue(self.exchange(process, self.keepalive(second))["ok"])
        self.assertEqual(self.destination.read_bytes(), original)
        self.assertEqual(json.loads(self.lease_path().read_text())["sequence"], 31)

    def test_playing_buffering_ad_and_disconnected_sources_cannot_get_paused_leases(self):
        for overrides in [{"paused": False}, {"buffering": True}, {"isAdvertisement": True},
                          {"connected": False, "event": "disconnected"}, {"documentID": ""}, {"documentID": None}]:
            with self.subTest(overrides=overrides):
                process = self.start_host()
                source = snapshot(**{"paused": True, "documentID": "paused-document", **overrides})
                self.assertTrue(self.exchange(process, source)["ok"])
                original = self.destination.read_bytes()
                self.assertFalse(self.exchange(process, self.keepalive(source))["ok"])
                self.assertEqual(self.destination.read_bytes(), original)

    def test_paused_lease_delivers_commands_and_lyrics_without_a_source_rewrite(self):
        process = self.start_host()
        source = snapshot(paused=True, documentID="paused-document")
        self.assertTrue(self.exchange(process, source)["ok"])
        original = self.destination.read_bytes()
        _, command = self.command_file(action="playPause", value=None)
        lyrics = self.lyrics_file()
        reply = self.exchange(process, self.keepalive(source))
        self.assertTrue(reply["ok"])
        self.assertEqual(reply["pausedKeepaliveAcknowledged"], source["sequence"])
        self.assertEqual(reply["command"]["id"], command["id"])
        self.assertEqual(reply["command"]["documentID"], source["documentID"])
        self.assertEqual(reply["lyricsPublication"], lyrics)
        self.assertEqual(self.destination.read_bytes(), original)

    def test_explicit_disconnect_tombstones_and_cannot_be_reopened_by_keepalive(self):
        process = self.start_host()
        source = snapshot(paused=True, documentID="paused-document")
        self.assertTrue(self.exchange(process, source)["ok"])
        self.assertTrue(self.exchange(process, self.keepalive(source))["ok"])
        self.assertTrue(self.exchange(process, {**source, "connected": False, "event": "disconnected"})["ok"])
        self.assertFalse(json.loads(self.lease_path().read_text())["connected"])
        self.assertFalse(self.exchange(process, self.keepalive(source))["ok"])

    def test_eof_and_framing_error_tombstone_only_the_current_native_session(self):
        for failing in [False, True]:
            with self.subTest(framing_error=failing):
                process = self.start_host()
                source = snapshot(paused=True, documentID="paused-document")
                self.assertTrue(self.exchange(process, source)["ok"])
                original = self.destination.read_bytes()
                path = self.lease_path()
                if failing:
                    process.stdin.write(struct.pack("=I", 0))
                    process.stdin.flush()
                process.stdin.close()
                process.wait(timeout=5)
                self.assertEqual(process.returncode == 0, not failing)
                self.assertEqual(self.destination.read_bytes(), original)
                self.assertFalse(json.loads(path.read_text())["connected"])

    def test_old_host_eof_never_clobbers_newer_host_snapshot_or_lease(self):
        older = self.start_host()
        source = snapshot(paused=True, documentID="older-document")
        self.assertTrue(self.exchange(older, source)["ok"])
        old_stored = json.loads(self.destination.read_text())
        old_path = self.lease_path(old_stored)
        newer = self.start_host()
        self.assertTrue(self.exchange(newer, snapshot(paused=True, documentID="newer-document", tabId=8, sequence=14))["ok"])
        new_stored = json.loads(self.destination.read_text())
        original = self.destination.read_bytes()
        new_path = self.lease_path(new_stored)
        new_lease = new_path.read_bytes()
        self.assertNotEqual(new_stored["nativeSessionID"], old_stored["nativeSessionID"])
        older.stdin.close()
        older.wait(timeout=5)
        self.assertEqual(self.destination.read_bytes(), original)
        self.assertEqual(new_path.read_bytes(), new_lease)
        self.assertTrue(json.loads(new_lease)["connected"])
        self.assertFalse(json.loads(old_path.read_text())["connected"])

    def test_paused_lease_expires_at_original_source_deadline(self):
        if not self.include_long_paused_expiry:
            self.skipTest("Use --include-long-paused-expiry for the real 90-second source-age test")
        process = self.start_host()
        source = snapshot(paused=True, documentID="paused-document", sampledAt=time.time() - 4)
        self.assertTrue(self.exchange(process, source)["ok"])
        original = self.destination.read_bytes()
        self.assertTrue(self.exchange(process, self.keepalive(source))["ok"])
        lease_path = self.lease_path()
        lease = lease_path.read_bytes()
        delay = max(0, 90.2 - (time.time() - source["sampledAt"]))
        print(f"\nWaiting {delay:.1f}s for original paused source expiry; receipt clocks remain unchanged", flush=True)
        time.sleep(delay)
        self.assertFalse(self.exchange(process, self.keepalive(source))["ok"])
        self.assertEqual(self.destination.read_bytes(), original)
        self.assertEqual(lease_path.read_bytes(), lease)

    def test_rejects_wrong_domain_source_and_boolean_types_then_accepts_next_frame(self):
        messages = [snapshot(pageURL="https://music.youtube.com.attacker.example/watch"),
                    snapshot(source="other-source"), snapshot(paused=1), snapshot(position=-1),
                    snapshot(playbackRate=0), snapshot()]
        result, replies = self.run_host(b"".join(frame(message) for message in messages))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual([reply["ok"] for reply in replies], [False] * 5 + [True])
        self.assertEqual(json.loads(self.destination.read_text())["pageURL"], messages[-1]["pageURL"])

    def test_malformed_json_rejected_without_losing_next_frame(self):
        result, replies = self.run_host(frame(b"{invalid-json") + frame(snapshot()))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual([reply["ok"] for reply in replies], [False, True])

    def test_oversized_and_zero_length_frames_rejected_without_writing(self):
        for length in (0, 65_537):
            with self.subTest(length=length):
                result, replies = self.run_host(struct.pack("=I", length))
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(replies, [])
                self.assertFalse(self.destination.exists())

    def test_fragmented_prefix_and_body_are_reassembled(self):
        message = frame(snapshot())
        process = subprocess.Popen([str(self.binary)], stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.environment)
        try:
            for chunk in (message[:1], message[1:3], message[3:8], message[8:]):
                process.stdin.write(chunk)
                process.stdin.flush()
                time.sleep(0.01)
            process.stdin.close()
            process.wait(timeout=5)
            self.assertEqual(process.returncode, 0, process.stderr.read().decode())
            self.assertEqual(decode_frames(process.stdout.read()), [expected_reply(ok=True, sequence=13)])
            self.assertTrue(self.destination.exists())
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            process.stdout.close()
            process.stderr.close()

    def test_truncated_prefix_and_body_rejected_without_writing(self):
        for raw in (b"\x08\x00", struct.pack("=I", 20) + b"{}"):
            with self.subTest(raw=raw):
                result, replies = self.run_host(raw)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(replies, [])
                self.assertFalse(self.destination.exists())

    def test_replayed_samples_cannot_undo_a_seek(self):
        captured = time.time()
        first = snapshot(documentID="document-a", sampledAt=captured, sampleMonotonic=10, sequence=20, clockRevision=2)
        seeked = snapshot(documentID="document-a", sampledAt=captured, sampleMonotonic=11, sequence=21, clockRevision=3, position=90)
        replay = snapshot(documentID="document-a", sampledAt=captured, sampleMonotonic=10.5, sequence=22, clockRevision=3, position=50)
        result, replies = self.run_host(frame(first) + frame(seeked) + frame(first) + frame(replay))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual([reply["ok"] for reply in replies], [True, True, False, False])
        self.assertEqual(json.loads(self.destination.read_text())["position"], 90)

    def test_delayed_source_samples_are_not_made_fresh_at_receipt(self):
        result, replies = self.run_host(frame(snapshot(sampledAt=time.time() - 10)))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies, [expected_reply(ok=False, error="stale-playback-snapshot")])
        self.assertFalse(self.destination.exists())

    def command_file(self, **overrides):
        command = {"id": "test-command", "createdAt": time.time(), "mediaId": "test-track", "action": "seekOffset", "value": 10}
        command.update(overrides)
        self.destination.parent.mkdir(parents=True, exist_ok=True)
        address = self.destination.parent / "playback-command.json"
        address.write_text(json.dumps(command))
        return address, command

    def test_command_is_scoped_to_track_and_only_consumed_after_page_ack(self):
        address, command = self.command_file()
        reply = {"type": "commandResult", "id": command["id"], "tabId": 7, "documentID": "document-a", "ok": True, "delivered": True}
        result, replies = self.run_host(frame(snapshot(documentID="document-a")) + frame(reply))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies[0]["command"]["id"], command["id"])
        self.assertEqual(replies[0]["command"]["tabId"], 7)
        self.assertEqual(replies[1], expected_reply(ok=True, commandAcknowledged=command["id"]))
        self.assertFalse(address.exists())
        saved = json.loads((self.destination.parent / "playback-command-result.json").read_text())
        self.assertTrue(saved["ok"])
        self.assertTrue(saved["delivered"])

    def test_failed_delivery_keeps_command_pending(self):
        address, command = self.command_file()
        reply = {"type": "commandResult", "id": command["id"], "tabId": 7, "ok": False, "delivered": False}
        result, replies = self.run_host(frame(snapshot()) + frame(reply))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies[1]["commandAcknowledged"], command["id"])
        self.assertTrue(address.exists())

    def test_commands_pin_the_native_host_session_and_accept_legacy_without_one(self):
        source = snapshot(documentID="command-session", paused=True)
        first = self.start_host()
        self.assertTrue(self.exchange(first, source)["ok"])
        first_session = json.loads(self.destination.read_text())["nativeSessionID"]
        address, command = self.command_file(nativeSessionID=first_session)
        offered = self.exchange(first, self.keepalive(source))["command"]
        self.assertEqual(offered["id"], command["id"])
        self.assertEqual(offered["nativeSessionID"], first_session)
        original = address.read_bytes()
        first.stdin.close()
        self.assertEqual(first.wait(timeout=5), 0)

        second = self.start_host()
        # A page-supplied field cannot impersonate the host's actual generation.
        reply = self.exchange(second, dict(source, nativeSessionID=first_session))
        second_session = json.loads(self.destination.read_text())["nativeSessionID"]
        self.assertNotEqual(first_session, second_session)
        self.assertNotIn("command", reply)
        self.assertEqual(address.read_bytes(), original)
        for wrong in [first_session, str(uuid.uuid4()), "", 7]:
            with self.subTest(session=wrong):
                self.command_file(nativeSessionID=wrong)
                self.assertNotIn("command", self.exchange(second, self.keepalive(source)))

        _, current = self.command_file(nativeSessionID=second_session)
        self.assertEqual(self.exchange(second, self.keepalive(source))["command"]["id"], current["id"])
        _, legacy = self.command_file(id="legacy-sessionless-command")
        self.assertEqual(self.exchange(second, self.keepalive(source))["command"]["id"], legacy["id"])

    def test_stale_mismatched_or_unsafe_commands_are_never_forwarded(self):
        cases = [{"createdAt": time.time() - 10}, {"mediaId": "different-track"}, {"value": 99999}, {"action": "unsupported"}]
        for overrides in cases:
            with self.subTest(overrides=overrides):
                address, command = self.command_file(**overrides)
                result, replies = self.run_host(frame(snapshot()))
                self.assertEqual(result.returncode, 0, result.stderr.decode())
                self.assertNotIn("command", replies[0])
                self.assertTrue(address.exists())

    def lyrics_file(self, **overrides):
        now = time.time()
        value = {"protocolVersion": 1, "revision": "test-revision", "mode": "macBeats",
                 "mediaId": "test-track", "title": "Test", "artist": "Artist", "status": "ready",
                 "message": "Ready", "source": "Test source", "timing": "word", "timingOffset": .25,
                 "style": "Constellation", "createdAt": now, "expiresAt": now + 8,
                 "lines": [{"text": "Safe <text>", "start": 1, "end": 2,
                            "words": [{"text": "Safe", "start": 1, "end": 1.4},
                                      {"text": "<text>", "start": 1.4, "end": 2}]}]}
        value.update(overrides)
        self.destination.parent.mkdir(parents=True, exist_ok=True)
        (self.destination.parent / "browser-lyrics.json").write_text(json.dumps(value))
        return value

    def test_lyrics_publication_delivered_on_change_and_explicit_request(self):
        lyrics = self.lyrics_file()
        result, replies = self.run_host(frame(snapshot(sequence=1)) + frame(snapshot(sequence=2))
                                        + frame({"type": "lyricsStatus"}))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies[0]["lyricsPublication"], lyrics)
        self.assertNotIn("lyricsPublication", replies[1])
        self.assertEqual(replies[2]["lyricsPublication"], lyrics)

    def test_mixed_source_word_timestamps_keep_counts_and_reject_false_claims(self):
        lines = [{"text": "Original phrase", "start": 1, "end": 3, "words": [
            {"text": "Original", "start": 1, "end": 2, "timing": "sourceWord"},
            {"text": "phrase", "start": 2.5, "end": 3, "timing": "estimated"}]}]
        value = self.lyrics_file(timing="mixed", sourceWordCount=1, estimatedWordCount=1, lines=lines)
        result, replies = self.run_host(frame(snapshot()))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies[0]["lyricsPublication"], value)
        for counts in [(2, 1), (1, 0), (-1, 1)]:
            self.lyrics_file(timing="mixed", sourceWordCount=counts[0], estimatedWordCount=counts[1], lines=lines)
            result, replies = self.run_host(frame(snapshot()))
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            self.assertNotIn("lyricsPublication", replies[0])
        for timing in ["word", "estimated"]:
            self.lyrics_file(timing=timing, lines=lines)
            result, replies = self.run_host(frame(snapshot()))
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            self.assertNotIn("lyricsPublication", replies[0])

    def test_expired_invalid_or_oversized_timelines_are_not_forwarded(self):
        for overrides in [{"expiresAt": time.time() - 1}, {"createdAt": time.time() + 0.8, "expiresAt": time.time() + 0.6}, {"mode": "unrecognized"},
                          {"timingOffset": 999}, {"lines": [{"text": "x", "start": -1, "end": 2, "words": []}]},
                          {"message": "x" * 500_001}]:
            with self.subTest(overrides=str(overrides)[:80]):
                self.lyrics_file(**overrides)
                result, replies = self.run_host(frame(snapshot()))
                self.assertEqual(result.returncode, 0, result.stderr.decode())
                self.assertNotIn("lyricsPublication", replies[0])

    def test_browser_mode_roundtrip_and_invalid_preferences(self):
        preference = {"type": "lyricsPreference", "id": "browser-request", "mode": "default",
                      "createdAt": time.time(), "tabId": 7, "mediaId": "test-track"}
        result, replies = self.run_host(frame(preference))
        self.assertEqual(result.returncode, 0, result.stderr.decode())
        self.assertEqual(replies, [expected_reply(ok=True, lyricsPreferenceAcknowledged="browser-request")])
        path = self.destination.parent / "browser-lyrics-preference.json"
        self.assertEqual(json.loads(path.read_text()), preference)
        for overrides in [{"mode": "other"}, {"createdAt": time.time() - 20}, {"tabId": -1}, {"textMode": "english-translation"}]:
            result, replies = self.run_host(frame({**preference, **overrides}))
            self.assertEqual(result.returncode, 0, result.stderr.decode())
            self.assertEqual(replies[0]["ok"], False)
            self.assertEqual(json.loads(path.read_text()), preference)

    def test_browser_romanized_preference_and_reading_origin_roundtrip(self):
        process = self.start_host()
        self.assertTrue(self.exchange(process, snapshot(documentID="reading-document"))["ok"])
        preference = {"type": "lyricsPreference", "id": "reading-one", "mode": "macBeats",
                      "textMode": "romanized", "createdAt": time.time(), "tabId": 7, "mediaId": "test-track"}
        self.assertTrue(self.exchange(process, preference)["ok"])
        path = self.destination.parent / "browser-lyrics-preference.json"
        self.assertEqual(json.loads(path.read_text()), preference)
        for origin in ["source", "local"]:
            value = self.lyrics_file(textMode="romanized", readingOrigin=origin, readingStatus="Supplied reading" if origin == "source" else "Locally converted")
            self.assertEqual(self.exchange(process, {"type":"lyricsStatus"})["lyricsPublication"], value)
        for invalid in [{"textMode":"english-translation"}, {"readingOrigin":"guessed"}, {"readingStatus":"x"*513}]:
            self.lyrics_file(**invalid)
            self.assertNotIn("lyricsPublication", self.exchange(process, {"type":"lyricsStatus"}))


    @staticmethod
    def provider_snapshot(service, **overrides):
        source, page, media, artwork = {
            "youtubeMusic": ("youtube-music-chrome", "https://music.youtube.com/watch?v=test-track", "test-track", "https://lh3.googleusercontent.com/test-artwork"),
            "spotify": ("spotify-chrome", "https://open.spotify.com/track/abc123", "spotify:track:abc123", "https://i.scdn.co/image/test-artwork"),
            "appleMusic": ("apple-music-chrome", "https://music.apple.com/us/song/test/123456", "apple-music:song:123456", "https://is1-ssl.mzstatic.com/image/thumb/test-artwork")
        }[service]
        return snapshot(**{"source": source, "pageURL": page, "mediaId": media, "artworkURL": artwork, **overrides})

    def preference_file(self, value):
        self.destination.parent.mkdir(parents=True, exist_ok=True)
        path = self.destination.parent / "music-source-preference.json"
        path.write_text(value if isinstance(value, str) else json.dumps(value))
        return path

    def test_worker_playback_start_timestamp_is_preserved_but_invalid_values_reject(self):
        for service in ["youtubeMusic", "spotify", "appleMusic"]:
            source = self.provider_snapshot(service, playbackStartedAt=time.time()-10000)
            result, replies = self.run_host(frame(source))
            self.assertTrue(replies[0]["ok"])
            self.assertEqual(json.loads(self.destination.read_text())["playbackStartedAt"], source["playbackStartedAt"])
            for invalid in [0, -1, time.time()+2, "1000", True]:
                with self.subTest(service=service, invalid=invalid):
                    result, replies = self.run_host(frame({**source, "playbackStartedAt": invalid}))
                    self.assertFalse(replies[0]["ok"])

    def test_three_web_providers_preserve_actual_source_clock_and_provider_identity(self):
        for service in ["youtubeMusic", "spotify", "appleMusic"]:
            with self.subTest(service=service):
                source = self.provider_snapshot(service, documentID="provider-document", sampleMonotonic=25,
                                                sampledAt=time.time(), clockRevision=2)
                result, replies = self.run_host(frame(source))
                self.assertEqual(result.returncode, 0, result.stderr.decode())
                self.assertTrue(replies[0]["ok"])
                saved = json.loads(self.destination.read_text())
                for key in ["source", "mediaId", "position", "duration", "playbackRate", "pageURL", "sampleMonotonic"]:
                    self.assertEqual(saved[key], source[key])

    def test_provider_origin_credentials_foreign_ports_and_artwork_spoofs_reject(self):
        for service in ["youtubeMusic", "spotify", "appleMusic"]:
            source = self.provider_snapshot(service)
            origin = source["pageURL"].split("/", 3)[2]
            mutations = [
                {"pageURL": f"https://{origin}.attacker.example/"},
                {"pageURL": f"http://{origin}/"}, {"pageURL": f"https://user:password@{origin}/"},
                {"pageURL": f"https://{origin}:444/"}, {"source": "spotify-native"},
                {"artworkURL": "file:///private/secret"}, {"artworkURL": "https://attacker.example/art"},
                {"artworkURL": source["artworkURL"].replace("https://", "https://user:secret@")}
            ]
            if service != "youtubeMusic":
                mutations += [{"mediaId": "unscoped"}, {"mediaId": "spotify:track:wrong" if service == "appleMusic" else "apple-music:song:123"}]
            for mutation in mutations:
                with self.subTest(service=service, mutation=mutation):
                    result, replies = self.run_host(frame({**source, **mutation}))
                    self.assertEqual(result.returncode, 0, result.stderr.decode())
                    self.assertFalse(replies[0]["ok"])
        result, replies = self.run_host(frame(self.provider_snapshot("spotify", pageURL="https://music.apple.com/")))
        self.assertFalse(replies[0]["ok"])

    def test_preference_is_validated_and_reloaded_on_every_ack_without_source_resampling(self):
        process = self.start_host()
        source = self.provider_snapshot("spotify", paused=True, documentID="spotify-document")
        self.assertEqual(self.exchange(process, source)["playbackPreference"], {"preferredService": "automatic"})
        original = self.destination.read_bytes()
        for preferred in ["youtubeMusic", "spotify", "spotify-app", "spotify-chrome", "appleMusic", "apple-music-app", "apple-music-chrome", "automatic"]:
            self.preference_file({"preferredService": preferred})
            reply = self.exchange(process, self.keepalive(source))
            self.assertEqual(reply["playbackPreference"], {"preferredService": preferred})
            self.assertEqual(self.destination.read_bytes(), original)
            invalid = self.exchange(process, {"bad": "request"})
            self.assertEqual(invalid["playbackPreference"], {"preferredService": preferred})
        for invalid in [{"preferredService": "other"}, {"preferredService": True}, {"preferredService": 1}, {}, "{broken", "x"*4097]:
            self.preference_file(invalid)
            reply = self.exchange(process, {"type": "lyricsStatus"})
            self.assertEqual(reply["playbackPreference"], {"preferredService": "automatic"})

    def test_commands_bind_service_tab_document_track_for_all_three_providers(self):
        for service in ["youtubeMusic", "spotify", "appleMusic"]:
            source = self.provider_snapshot(service, documentID="command-document")
            valid = {"mediaId": source["mediaId"], "source": source["source"], "tabId": source["tabId"],
                     "documentID": source["documentID"], "trackIdentifier": source["mediaId"]}
            for mutation in [{"source": "other"}, {"tabId": 99}, {"documentID": "other"}, {"mediaId": "other"}, {}]:
                with self.subTest(service=service, mutation=mutation):
                    address, command = self.command_file(**{**valid, **mutation})
                    result, replies = self.run_host(frame(source))
                    self.assertEqual(result.returncode, 0, result.stderr.decode())
                    if mutation:
                        self.assertNotIn("command", replies[0])
                    else:
                        self.assertEqual(replies[0]["command"]["source"], source["source"])
                        self.assertEqual(replies[0]["command"]["tabId"], source["tabId"])
                        self.assertEqual(replies[0]["command"]["documentID"], source["documentID"])

    def test_native_youtube_lyrics_never_bind_to_spotify_or_apple_even_when_tuple_matches(self):
        for service in ["spotify", "appleMusic"]:
            process = self.start_host()
            source = self.provider_snapshot(service, documentID="provider-document")
            self.assertTrue(self.exchange(process, source)["ok"])
            reply = self.exchange(process, self.native_lyrics(source))
            self.assertFalse(reply["ok"])
            self.assertFalse((self.destination.parent / "native-youtube-lyrics.json").exists())

    def test_browser_lyrics_are_only_published_for_matching_connected_youtube_snapshot(self):
        process = self.start_host()
        publication = self.lyrics_file()
        self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        for service in ["spotify", "appleMusic"]:
            source = self.provider_snapshot(service, documentID=service)
            publication = self.lyrics_file(mediaId=source["mediaId"])
            reply = self.exchange(process, source)
            self.assertNotIn("lyricsPublication", reply)
            self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))
        source = self.provider_snapshot("youtubeMusic", documentID="youtube-document")
        self.lyrics_file(mediaId="different-track")
        self.assertNotIn("lyricsPublication", self.exchange(process, source))
        publication = self.lyrics_file(mediaId=source["mediaId"])
        self.assertEqual(self.exchange(process, {"type": "lyricsStatus"})["lyricsPublication"], publication)
        self.assertTrue(self.exchange(process, {**source, "sequence": 14, "connected": False})["ok"])
        self.assertNotIn("lyricsPublication", self.exchange(process, {"type": "lyricsStatus"}))

    def test_new_services_keep_replay_protection_ad_control_rejection_and_pause_leases(self):
        for service in ["spotify", "appleMusic"]:
            process = self.start_host()
            source = self.provider_snapshot(service, documentID="chronology-"+service, sampledAt=time.time(),
                                            sampleMonotonic=10, clockRevision=1, paused=True)
            self.assertTrue(self.exchange(process, source)["ok"])
            self.assertFalse(self.exchange(process, source)["ok"])
            self.assertTrue(self.exchange(process, self.keepalive(source))["ok"])
            later = {**source, "sequence": 14, "sampleMonotonic": 11, "position": 90, "clockRevision": 2}
            self.assertTrue(self.exchange(process, later)["ok"])
            self.assertFalse(self.exchange(process, {**later, "sequence": 15, "sampleMonotonic": 10.5})["ok"])
            _, command = self.command_file(mediaId=source["mediaId"])
            self.assertNotIn("command", self.exchange(process, {**later, "sequence": 15, "isAdvertisement": True}))
            self.assertFalse(self.exchange(process, self.keepalive(later))["ok"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path,
                        default=Path(__file__).resolve().parents[1] / ".build/debug/VerciBridge")
    parser.add_argument("--include-long-paused-expiry", action="store_true",
                        help="Also wait for the real 90-second paused-source deadline")
    args, remaining = parser.parse_known_args()
    NativeHostTests.binary = args.binary.resolve()
    NativeHostTests.include_long_paused_expiry = args.include_long_paused_expiry
    if not NativeHostTests.binary.is_file():
        parser.error(f"Native host is missing: {NativeHostTests.binary}. Build VerciBridge first.")
    unittest.main(argv=[sys.argv[0], *remaining])
