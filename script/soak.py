"""Exercise the real background recorder using ten temporary, pinned projects."""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import time

def run(base, app, seconds):
    vault = base / "Vault"
    vault.mkdir()
    roots = [base / ("Project %d" % n) for n in range(10)]
    for root in roots:
        root.mkdir()
        (root / "Main.swift").write_text("let version = 0\n")
    (vault / "settings.json").write_text(json.dumps(dict(
        discover=False, storePrompts=False, pinned=list(map(str, roots)))))
    def check(root, version):
        db = vault / (hashlib.sha256(str(root).encode()).hexdigest() + ".sqlite")
        if not db.exists():
            return False
        with sqlite3.connect(db.as_uri()+"?mode=ro", uri=True) as conn:
            row = conn.execute("SELECT delta FROM frames ORDER BY seq DESC LIMIT 1").fetchone()
            key = hashlib.sha256(("let version = %d\n" % version).encode()).hexdigest()
            return bool(row and key in row[0])
    env = dict(os.environ, REWIND_HOME=str(vault))
    proc = subprocess.Popen([app, "--background-test"], env=env)
    start = time.monotonic()
    try:
        peak = 0
        version = 0
        while True:
            t = time.monotonic()
            if version:
                for root in roots:
                    (root / "Main.swift").write_text("let version = %d\n" % version)
            while not all(check(root, version) for root in roots):
                if proc.poll() is not None or time.monotonic()-t > 90:
                    raise RuntimeError("Missing revisions: "+str([r.name for r in roots if not check(r,version)]))
                time.sleep(.25)
            rss = int(subprocess.check_output(["ps","-o","rss=","-p",str(proc.pid)]))
            peak = max(peak, rss)
            print("10/10 verified · round %d · %.2f s · RSS %.1f MiB" %
                  (version, time.monotonic()-t, rss/1024),flush=True)
            if version and time.monotonic()-start >= seconds:
                break
            version += 1
            if seconds > 600:
                time.sleep(25)
        print("Elapsed %.1f s · peak sampled RSS %.1f MiB"%(time.monotonic()-start,peak/1024))
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=12)

with tempfile.TemporaryDirectory(dir=os.environ["REWIND_WORK_DIR"]) as folder:
    run(Path(folder).resolve(), sys.argv[1], int(sys.argv[2]))
