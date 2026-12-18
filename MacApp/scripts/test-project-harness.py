#!/usr/bin/env python3
"""Prove fixture deadlines stop only their own complete process session."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
run_group = runpy.run_path(str(ROOT / "scripts/test-project.py"))["run_group"]


def running(pid):
    result = subprocess.run(["ps", "-o", "stat=", "-p", str(pid)], capture_output=True, text=True)
    return bool(result.stdout.strip()) and not result.stdout.strip().startswith("Z")


def main():
    checks = 0
    code, output = run_group([sys.executable, "-c", "import sys; print('out'); print('err', file=sys.stderr)"])
    assert code == 0 and "out" in output and "err" in output; checks += 1
    code, output = run_group([sys.executable, "-c", "raise SystemExit(23)"])
    assert code == 23; checks += 1
    with tempfile.TemporaryDirectory(prefix="MacBeatsGroupDeadline-") as directory:
        for ignores_term in [False, True]:
            record = Path(directory) / (str(ignores_term) + ".json")
            child = "import signal,time; " + ("signal.signal(signal.SIGTERM,signal.SIG_IGN); " if ignores_term else "") + "print('child-live',flush=True); time.sleep(30)"
            parent = "\n".join([
                "import json,os,pathlib,signal,subprocess,sys,time",
                "signal.signal(signal.SIGTERM,signal.SIG_IGN)" if ignores_term else "pass",
                "child=subprocess.Popen([sys.executable,'-c'," + repr(child) + "])",
                "pathlib.Path(" + repr(str(record)) + ").write_text(json.dumps({'parent':os.getpid(),'child':child.pid,'group':os.getpgrp()}))",
                "print('parent-live',flush=True)", "time.sleep(30)",
            ])
            start = time.monotonic()
            code, output = run_group([sys.executable, "-c", parent], timeout=0.3)
            elapsed = time.monotonic() - start
            ids = json.loads(record.read_text())
            assert code == 124 and "parent-live" in output and "child-live" in output; checks += 1
            assert elapsed < 4, (elapsed, output); checks += 1
            assert ids["group"] == ids["parent"] and ids["group"] != os.getpgrp(); checks += 1
            assert not running(ids["parent"]) and not running(ids["child"]), ids; checks += 1
    print(f"PASS {checks} fixture-harness checks: success/stderr, nonzero status, own-session isolation, partial output, bounded TERM and forced KILL of parent+child; no production preferences or apps")


if __name__ == "__main__":
    main()
