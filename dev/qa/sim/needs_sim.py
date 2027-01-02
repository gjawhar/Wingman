"""Decides whether a CI run needs the firmware simulator (Gihad, 2026-12-22).

Small wording or layout changes: the quick checks only, then Gihad's radio.
Changes to settings, saved data or how flights are recorded: the simulator first.
Every release: one full simulator run on the final head ([release] or label release).

Reads EVENT, MSG, LABELS, BEFORE, BASE from the environment (set by qa.yml) and writes
run=yes|no to $GITHUB_OUTPUT. Run locally: EVENT=push BEFORE=<sha> python3 qa/sim/needs_sim.py
"""
import os
import re
import subprocess
import sys

# Files whose change means settings, saved data or flight recording may change, plus the
# simulator kit itself. Wording and layout files (screens, compare, draw) are not here.
DATA_PATHS = [
    r"^apps/wingman/wm_(config|flight|history|host|settings|widget)\.lua$",
    r"^shared/counter/cnt_(core|config)\.lua$",
    r"^src/(wm_(config|flight|history|host|settings|widget)|cnt_(core|config))\.lua$",
    r"^src/(fc_widget)\.lua$",
    r"^template/main\.lua\.in$",
    r"^FLIGHTCOUNTDATA_SPEC\.md$",
    r"^qa/sim/(?!model/)",   # the simulator kit (model round trip has its own workflow)
    r"^qa/fixtures/",
    r"^\.github/workflows/qa\.yml$",
]

def out(run, why):
    print("simulator: %s (%s)" % (run, why))
    gh = os.environ.get("GITHUB_OUTPUT")
    if gh:
        open(gh, "a").write("run=%s\n" % run)
    sys.exit(0)

event = os.environ.get("EVENT", "")
msg = os.environ.get("MSG", "")
labels = os.environ.get("LABELS", "").split()
if event == "workflow_dispatch":
    out("yes", "manual run")
if re.search(r"\[(sim|release)\]", msg, re.I):
    out("yes", "commit message asks for it")
if {"sim", "release"} & set(labels):
    out("yes", "pull request label")
base = os.environ.get("BASE") if event == "pull_request" else os.environ.get("BEFORE")
if not base or set(base) == {"0"}:
    out("yes", "new branch, nothing to compare against")
try:
    files = subprocess.run(["git", "diff", "--name-only", base, "HEAD"], check=True,
                           capture_output=True, text=True).stdout.split()
except subprocess.CalledProcessError:
    out("yes", "cannot diff against %s" % base[:7])
files = [re.sub(r"^dev/", "", f) for f in files]   # the code lives in dev/ since 2027-01-02
hits = [f for f in files if any(re.search(p, f) for p in DATA_PATHS)]
if hits:
    out("yes", "settings, saved data or recording files changed: " + ", ".join(hits[:6]))
out("no", "%d files changed, none touch settings, saved data or recording; quick checks only" % len(files))
