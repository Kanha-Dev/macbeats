#!/usr/bin/env python3
"""Opt-in integration check against the active YTM tab; restores playback afterward."""
import argparse
import json
import pathlib
import time
import uuid

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--allow-playback-control", action="store_true", required=True)
parser.add_argument("--output", default="build/live-sync-result.json")
parser.add_argument("--controls-only", action="store_true", help="Check controls, clock and audio without requiring catalog lyrics")
parser.add_argument("--skip-audio", action="store_true", help="Respect disabled audio capture; check playback and seeking only")
args = parser.parse_args()
support = pathlib.Path.home() / "Library/Application Support/VerciClone"
report = {"checks": [], "scope": "Active Chrome metadata, native command acknowledgments, app heartbeat and lyric timestamps; no audio saved."}
report["controlsOnly"] = args.controls_only
if args.controls_only:
    report["scope"] = "Active Chrome commands, playback clock, heartbeat and local audio; lyric accuracy is not checked."


def read(name):
    return json.loads((support / name).read_text())


def wait_for(predicate, message, timeout=6):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            value = predicate()
            if value:
                return value
        except (OSError, ValueError, KeyError):
            pass
        time.sleep(0.05)
    raise AssertionError(message)


def snapshot():
    value = read("playback.json")
    now = time.time()
    fresh = -1 <= now - value["receivedAt"] < 3
    if not fresh and value.get("paused") and not value.get("buffering") and not value.get("isAdvertisement"):
        # A native sidecar may keep a frozen paused scene available, but it
        # cannot advance or renew the original source clock past ninety seconds.
        session = value.get("nativeSessionID", "")
        try:
            uuid.UUID(session)
            lease = read("BridgeSessions/" + session + ".json")
            fresh = (lease.get("connected") is True and lease.get("sessionID") == session
                     and all(lease.get(k) == value.get(k) for k in ("tabId", "documentID", "sequence"))
                     and -1 <= now - value.get("sampledAt", value["observedAt"]) < 90
                     and -1 <= now - value["receivedAt"] < 90
                     and -1 <= now - lease["publishedAt"] < 3
                     and -1 <= now - lease["receivedAt"] < 3
                     and 0 <= time.monotonic() - lease["receivedUptime"] < 3)
        except (OSError, ValueError, KeyError):
            fresh = False
    assert value.get("connected") and fresh, "Chrome snapshot is stale"
    return value


def diagnostics():
    file = support / "runtime-diagnostics.json"
    assert time.time() - file.stat().st_mtime < 2.5, "App heartbeat froze"
    return read(file.name)


def command(action, value=None):
    current = snapshot()
    assert current.get("mediaId") == media_id, "The user changed tracks; controls stopped"
    command_id = str(uuid.uuid4())
    payload = {"id": command_id, "createdAt": time.time(), "mediaId": media_id,
               "trackIdentifier": media_id, "action": action}
    if value is not None:
        payload["value"] = value
    temporary = support / "playback-command.test.tmp"
    temporary.write_text(json.dumps(payload))
    temporary.replace(support / "playback-command.json")
    result = wait_for(lambda: (r if (r := read("playback-command-result.json")).get("id") == command_id else None),
                      "The music page did not acknowledge the command", timeout=4)
    assert result.get("ok") and result.get("delivered"), f"Command failed: {result.get('error')}"
    return result


def check(name, evidence):
    report["checks"].append({"name": name, "passed": True, **evidence})
    print("PASS", name, json.dumps(evidence, sort_keys=True), flush=True)


initial = snapshot()
media_id = initial.get("mediaId")
assert media_id and not initial.get("isAdvertisement"), "Play an eligible song first"
initial_position = initial["position"]
initial_paused = initial["paused"]
started = time.monotonic()
report["mediaId"] = media_id

try:
    baseline = wait_for(lambda: (d if (d := diagnostics()).get("trackID") == media_id else None), "App did not adopt the active track")
    first_mtime = (support / "runtime-diagnostics.json").stat().st_mtime
    wait_for(lambda: diagnostics() if (support / "runtime-diagnostics.json").stat().st_mtime > first_mtime else None,
             "App heartbeat did not advance")
    check("Responsive app heartbeat", {"snapshotAdoptionMs": round(baseline.get("snapshotAdoptionDelay", 0) * 1000, 2)})
    if not args.controls_only:
        wait_for(lambda: (d if (d := diagnostics()).get("trackID") == media_id and d.get("lyricWords", 0) > 0 else None),
                 "No matching lyric timeline loaded for the active recording", timeout=20)

    if not initial_paused:
        command("playPause")
        paused = wait_for(lambda: (s if (s := snapshot())["paused"] else None), "Chrome did not pause")
        wait_for(lambda: (d if (d := diagnostics()).get("paused") and not d.get("audioRunning") else None),
                 "Pause did not freeze presentation and stop audio analysis")
        first = paused["position"]
        first_sequence = paused["sequence"]
        second = wait_for(lambda: (s if (s := snapshot())["paused"] and s["sequence"] > first_sequence else None), "Paused heartbeat missing")
        assert abs(second["position"] - first) < 0.05, "Paused clock drifted"
        check("Pause freezes clock and stops analysis", {"positionDriftMs": round(abs(second["position"] - first) * 1000, 2)})

    # Compare the two actual app consumers against the persisted browser
    # publication. Native-body assistance is revision-bound and intentionally
    # never stored in a reusable generic catalog cache.
    words = []
    target = min(20, initial["duration"] * 0.25)
    if not args.controls_only:
        publication = read("browser-lyrics.json")
        assert publication["mediaId"] == media_id and publication["expiresAt"] > time.time()
        assert publication["timing"] in ("word", "mixed", "estimated", "line")
        words = [word for line in publication["lines"] for word in line["words"]]
        report["sourceTiming"] = publication["timing"]
        report["source"] = publication["source"]
        report["accuracyScope"] = "Playback clock and agreement between published and rendered source cues; no perceptual audio ground truth."
        selected = next((word for word in words if word["end"] - word["start"] > 1.2 and word["start"] > 4), words[0])
        target = selected["start"] + min(0.15, (selected["end"] - selected["start"]) / 4)
    previous_revision = snapshot().get("clockRevision", 0)
    command("seekTo", target)
    sought = wait_for(lambda: (s if (s := snapshot()).get("clockRevision", 0) > previous_revision and abs(s["position"] - target) < 1 else None),
                      "Seek did not reset the source clock")
    if snapshot()["paused"]:
        command("playPause")
    shown = wait_for(lambda: (d if (d := diagnostics()).get("trackID") == media_id and not d.get("paused") and (args.controls_only or d.get("activeWordIndex", -1) >= 0) else None),
                     "No timed word was presented after seek", timeout=5)
    index = shown["activeWordIndex"]
    if not args.controls_only:
        assert 0 <= index < len(words), "Rendered index exceeds the provider timeline"
        expected = words[index]
        assert abs(expected["start"] - shown["wordStart"]) < 0.001
        assert abs(expected["end"] - shown["wordEnd"]) < 0.001
        assert shown["wordStart"] <= shown["lyricPosition"] < shown["wordEnd"] + 0.75
    check("Seek resets clock" if args.controls_only else "Seek resets clock and selects the source-timed word", {
        "revision": sought.get("clockRevision"), "activeWordIndex": index,
        "source": shown.get("timing"), "snapshotAdoptionMs": round(shown.get("snapshotAdoptionDelay", 0) * 1000, 2)})
    check("Playback resumes" if args.controls_only else "Playback resumes with active rendering", {"audioRunning": shown.get("audioRunning"), "style": shown.get("style")})
    if args.skip_audio:
        report["audioCheck"] = "Skipped explicitly; existing audio preference retained"
    else:
        reactive = wait_for(lambda: (d if (d := diagnostics()).get("audioRunning") and d.get("audioLevel", 0) > 0.005 else None),
                            "Chrome audio analysis did not resume with music", timeout=8)
        check("Chrome audio resumes without blocking the renderer", {"level": round(reactive["audioLevel"], 3)})
    report["passed"] = True
except Exception as error:
    report["passed"] = False
    report["error"] = str(error)
    print("FAIL", error, flush=True)
finally:
    try:
        if snapshot().get("mediaId") == media_id:
            restored = min(initial_position + (0 if initial_paused else time.monotonic() - started), initial["duration"] - 1)
            command("seekTo", max(0, restored))
            if snapshot()["paused"] != initial_paused:
                command("playPause")
            report["restoredPlayback"] = True
    except Exception as error:
        report["restoreError"] = str(error)
    destination = pathlib.Path(args.output)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(report, indent=2) + "\n")

raise SystemExit(0 if report.get("passed") else 1)
