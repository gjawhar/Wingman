"""Checks every generated dataset against the REAL 3.1.0 code (lupa).

    python3 qa/datasets/gen.py && python3 qa/datasets/verify.py [--app Wingman]

For each model in expected.json: it binds to its own record, is not in the
error state, and shows the expected Lifetime, logged, Flights before, Today,
month and year. Files listed under "unchanged" must keep their bytes.
Runs on a scratch copy, so the generated data stays pristine.
"""
import argparse, hashlib, json, os, shutil, sys, tempfile

try:
    import lupa.lua54 as lupa   # the radio runs Lua 5.4; plain `import lupa` is 5.5
except ImportError:
    import lupa

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "qa", "datasets", "out")


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--app", default="Wingman", help="folder holding core.lua (default Wingman)")
    ap.add_argument("--load-budget", type=int, default=0,
                    help="fail when loading one model costs more instructions (0 = report only; "
                         "3.1.0 loads the whole log in create, so it is measured, not enforced)")
    a = ap.parse_args()
    os.environ["TZ"] = "UTC"
    try:
        import time; time.tzset()
    except AttributeError:
        pass
    appdir = os.path.join(ROOT, a.app)
    src = open(os.path.join(ROOT, "qa", "datasets", "verify.lua"), encoding="utf-8").read()
    total_fail, worst_all = 0, 0
    for name in sorted(os.listdir(OUT)):
        exp = json.load(open(os.path.join(OUT, name, "expected.json")))
        scratch = tempfile.mkdtemp(prefix="ds-")
        shutil.copytree(os.path.join(OUT, name), os.path.join(scratch, name))
        droot = os.path.join(scratch, name)
        before = {p: sha(os.path.join(droot, p)) for p in exp.get("unchanged", [])}
        lua = lupa.LuaRuntime(unpack_returned_tuples=True)
        run = lua.eval('function(s, ...) return assert(load(s, "verify.lua"))(...) end')
        results, fails, worst = run(src, droot, lua.table_from(json.loads(json.dumps(exp)), recursive=True), appdir)
        print("%s: %s" % (name, exp.get("notes", "")))
        for i in range(1, len(results) + 1):
            print(results[i])
        for p, h in before.items():
            ok = sha(os.path.join(droot, p)) == h
            print(("  ok   " if ok else "  FAIL ") + p + " left unchanged")
            fails += 0 if ok else 1
        total_fail += fails
        worst_all = max(worst_all, worst)
        shutil.rmtree(scratch)
    print("\nworst counter load: ~%d instructions" % worst_all)
    if a.load_budget and worst_all > a.load_budget:
        print("  FAIL worst load %d over the budget of %d" % (worst_all, a.load_budget))
        total_fail += 1
    print("%s" % ("ALL DATASETS PASS" if total_fail == 0 else "%d FAILURE(S)" % total_fail))
    sys.exit(1 if total_fail else 0)


if __name__ == "__main__":
    main()
