"""Reads a simulator CI run from the cloud, where Actions artifacts can't be downloaded.

    python3 qa/sim/notes_to_shots.py <commit sha> [out dir]

Finds the X20RS simulator job of that commit, prints its summary notes, and rebuilds
the screenshots that qa/sim/shots_to_notes.py put into its annotations (half size JPEG).
Needs only `gh api` (REST), which the cloud allows.
"""
import base64, collections, json, os, subprocess, sys


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", path]))


sha = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else "qa-sim-shots"
os.makedirs(out, exist_ok=True)
REPO = os.environ.get("QA_REPO", "gjawhar/wingman")
runs = api("repos/%s/commits/%s/check-runs" % (REPO, sha))["check_runs"]
for r in runs:
    print("%-55s %s %s" % (r["name"], r["status"], r["conclusion"]))
want = os.environ.get("QA_JOB", "")
job = [r for r in runs if (r["name"] == want[1:] if want.startswith("=") else (want or "X20RS") in r["name"])]
if not job:
    sys.exit("no simulator job matching %r for this commit" % (want or "X20RS"))
notes = []
for j in job:   # a commit can have two runs of a job (push and pull request): read them all
    notes += api("repos/%s/check-runs/%d/annotations?per_page=100" % (REPO, j["id"]))
shots = collections.defaultdict(dict)
for n in notes:
    t = n.get("title") or ""
    if t.startswith("shot "):
        parts_ = t.split(" ")
        if len(parts_) != 3 or "/" not in parts_[2]:
            print("\n" + t + "\n  " + n["message"])
            continue
        _, name, ij = parts_
        i, _n = ij.split("/")
        shots[name][int(i)] = n["message"]
    elif "Node.js" not in n["message"]:
        print("\n" + t + "\n  " + n["message"].replace(" || ", "\n  "))
for name, parts in shots.items():
    p = os.path.join(out, name + ".jpg")
    open(p, "wb").write(base64.b64decode("".join(parts[i] for i in sorted(parts))))
    print("screenshot:", p)
