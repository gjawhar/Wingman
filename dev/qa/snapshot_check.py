"""Compares the render harness's SVGs with the approved snapshots.

    python3 harness/render.py && python3 qa/snapshot_check.py            # check
    python3 qa/snapshot_check.py --update                                 # approve the current renders

The approved set lives in qa/snapshots/<set>/ (default: wingman-3.1.0, the
screens Gihad approved as "works exactly as wanted"). A screen that changed,
appeared or disappeared fails the check until design signs off and the set is
updated in the same PR. Renders are deterministic (same code, same bytes).
"""
import argparse, filecmp, os, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "harness", "out")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", default="wingman-3.1.0")
    ap.add_argument("--update", action="store_true")
    ap.add_argument("--out", default=None, help="render folder (default harness/out)")
    a = ap.parse_args()
    global OUT
    if a.out:
        OUT = os.path.join(ROOT, a.out)
    ref = os.path.join(ROOT, "qa", "snapshots", a.set)
    got = sorted(f for f in os.listdir(OUT) if f.endswith(".svg")) if os.path.isdir(OUT) else []
    if not got:
        print("no renders in harness/out: run python3 harness/render.py && python3 qa/render_extra.py first")
        sys.exit(1)
    if a.update:
        if os.path.isdir(ref):
            shutil.rmtree(ref)
        os.makedirs(ref)
        for f in got:
            shutil.copy(os.path.join(OUT, f), ref)
        print("approved %d screens into qa/snapshots/%s" % (len(got), a.set))
        return
    want = sorted(f for f in os.listdir(ref) if f.endswith(".svg"))
    changed = [f for f in got if f in want and not filecmp.cmp(os.path.join(OUT, f), os.path.join(ref, f), shallow=False)]
    new = [f for f in got if f not in want]
    gone = [f for f in want if f not in got]
    for label, lst in (("changed", changed), ("new", new), ("missing", gone)):
        for f in lst:
            print("  %-8s %s" % (label, f))
    if changed or new or gone:
        print("%d of %d screens differ from qa/snapshots/%s" % (len(changed) + len(new) + len(gone), len(want), a.set))
        sys.exit(1)
    print("all %d screens match qa/snapshots/%s" % (len(want), a.set))


if __name__ == "__main__":
    main()
