"""Self-tests: proves each check can fail.

    python3 qa/selftest.py            # every planted bug must turn its check red
    python3 qa/selftest.py --list

Each entry plants one bug that a check exists to catch (in a scratch copy of the
repo, never in the working tree) and runs that check. The check must FAIL. A
planted bug that leaves its check green means the check guards nothing: the
self-test fails and CI goes red. Add an entry here with every new check.
"""
import os, shutil, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PY = sys.executable

# (name, file, find, replace, command)  -- find must occur exactly once
PLANTS = [
    ("an unreadable log shown as zero flights (the 1.x bug)",
     "Wingman/core.lua",
     "  if not content then\n    S.loaded, S.loadError = false, err\n    return false\n  end\n  S.needNl",
     "  if not content then content = \"\" end\n  S.needNl",
     ["harness/run.py"]),
    ("two widgets log one activation twice",
     "Wingman/core.lua", "local DEDUPE_SEC   = 5", "local DEDUPE_SEC   = 0",
     ["harness/run.py"]),
    ("one count per power cycle forgotten",
     "Wingman/core.lua", "  S.countedThisPower[S.key] = true\n", "  S.countedThisPower[S.key] = nil\n",
     ["harness/run.py"]),
    ("modules loaded at power-up (the 3.0.0 RAM kill)",
     "Wingman/main.lua", "local function init()\n  system.registerWidget({",
     "local function init()\n  loadModules()\n  system.registerWidget({",
     ["harness/wm_smoke.py"]),
    ("a paint over the instruction budget",
     "Wingman/main.lua", "  local t0 = os.clock()\n  perf.markAt = t0",
     "  for _ = 1, 20000 do end\n  local t0 = os.clock()\n  perf.markAt = t0",
     ["harness/wm_smoke.py"]),
    ("a change-tracking step that never flags a hot cylinder",
     "Wingman/wm_history.lua",
     'key = "t2max",  label = "Cylinder 2 max temp", yellow = 15,   red = 25,',
     'key = "t2max",  label = "Cylinder 2 max temp", yellow = 150,  red = 250,',
     ["harness/wm_replay.py", "--ref"]),
    ("a screen that changed without a sign-off",
     "Wingman/screen.lua", 'draw.tile(8, 8, 124, h - 16, "Today"', 'draw.tile(8, 8, 124, h - 16, "Tday"',
     ["harness/render.py", "&&", "qa/render_extra.py", "&&", "qa/snapshot_check.py"]),
    ("a typo in a global table (globals.py missed these)",
     "Wingman/core.lua", "local core = {}\n", "local core = {}\nlocal _typo = sytem.getVersion\n",
     ["tools/lua_lint.py", "Wingman"]),
    ("lua_lint no longer reports syntax errors",
     "tools/lua_lint.py",
     'self.problems.append("%s: syntax error: %s" % (self.path, str(e).splitlines()[0][:200]))',
     'pass',
     ["tools/tests/test_build.py"]),
    ("the template app writes a global",
     "template/app/x_app.lua", None, "leakedGlobal = 1\n",
     ["tools/build.py", "template"]),
    ("a label wider than its room",
     "copy/width-checks.csv", ",No flights logged yet,",
     ",No flights logged yet in this model so far this season,",
     ["copy/tools/copy_width.py", "--file", "copy/width-checks.csv"]),
    ("a dataset whose counts 3.1.0 would show differently",
     "qa/datasets/gen.py", "    m.flight(NOW - 3600)                    # two today\n",
     "    m.flight(NOW - 3600)                    # two today\n    m.rows.append(\"%d,%s,f,1,\" % (NOW - 900, date(NOW - 900)))\n",
     ["qa/datasets/gen.py", "&&", "qa/datasets/verify.py"]),
    ("a run that was never counted replaces a flight's graph (4.3)",
     "apps/wingman/wm_host.lua", "    if S.slotMarker[slot] == nil then return slot end\n", "",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("the ground run is kept in the flight's graph (4.3)",
     "apps/wingman/wm_flight.lua",
     'and S.state ~= "flight" then\n    S.win, S.winAt = {}, inp.now            -- on the ground: no timeline (4.3), only the running maxima\n'
     '  elseif inp.now - S.winAt >= F.CFG.window then\n    local row = { t = inp.now - fl.countedAt,',
     'and false then\n  elseif inp.now - S.winAt >= F.CFG.window then\n    local row = { t = inp.now - (fl.countedAt or fl.startAt),',
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("Plane power blinks off on a short telemetry drop (4.5)",
     "apps/wingman/wm_phase.lua", "local POWER_GONE = 3\n", "local POWER_GONE = 0\n",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("the search fills a sensor row the pilot emptied (4.6)",
     "apps/wingman/wm_host.lua", "    if s.on and (job.force or not s.src) then ", "    s.on = true if job.force or not s.src then ",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a \"---\" picked in a sensor row counts as a sensor (4.6)",
     "apps/wingman/wm_host.lua", ' and n ~= "---"          -- none', '          -- none',
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a status colour without its reason in words (4.3)",
     "apps/wingman/wm_detail.lua", '    return "Just outside the usual range, still normal."', '    return ""',
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a reading on the edge makes the colors blink (4.6)",
     "apps/wingman/wm_phase.lua", "local HOLD, GONE = 2, 5\n", "local HOLD, GONE = 0, 5\n",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("the battery colors ignore the voltage alarm (4.6)",
     "apps/wingman/wm_phase.lua", "LOW.at, LOW.on, LOW.since = alarm + 2, false, nil", "LOW.at, LOW.on, LOW.since = 74, false, nil",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a voltage in a color that belongs to another number (4.6.1)",
     "apps/wingman/wm_phase.lua", "local shown = math.floor(v * 10 + 0.5)", "local shown = math.floor(v * 10)",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a slow drift across a step makes the voltage blink (4.6.1)",
     "apps/wingman/wm_phase.lua", "math.floor(v * 10 + 0.000001)", "shown",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("landing in the middle of thinning finishes it in one wakeup (4.6.1)",
     "apps/wingman/wm_flight.lua", "  local s = {\n    startAt = fl.startAt", "  if fl.thin then thinStep(fl, #F.TRACE_COLS) end\n  local s = {\n    startAt = fl.startAt",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a dip leaves the voltage red after it came back (4.6.1)",
     "apps/wingman/wm_phase.lua", "local BACK_HOLD = 10", "local BACK_HOLD = 1e9",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("the spoken alarm without its warning tone (4.6)",
     "apps/wingman/wm_host.lua", "  pcall(system.playTone, 2000, 200, 100)\n", "",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("an old \"Limit reached\" row shown as it was written (4.6)",
     "apps/wingman/wm_history.lua", 'word = word == "Limit reached" and "Alarm" or word', "word = word",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a touch-and-go counted twice (4.6)",
     "apps/wingman/wm_widget.lua", "    core.oneAlways = true", "    core.oneAlways = false",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("no second flight after the ignition goes off (4.6)",
     "apps/wingman/wm_host.lua", "    S.ignOff = nil\n    core.cycleOver()\n", "    S.ignOff = nil\n",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("landing with the switch still on counts the flight twice (4.6)",
     "shared/counter/cnt_core.lua", "      if core.oneAlways then c.latched = true end\n", "",
     ["tools/build.py", "wingman", "&&", "harness/wm_life.py"]),
    ("another plane's flights stop counting (4.6)",
     "apps/wingman/wm_host.lua", "    S.cycleKey, S.ignOff = k, nil\n    core.cycleOver()\n", "    S.cycleKey, S.ignOff = k, nil\n",
     ["tools/build.py", "wingman", "&&", "harness/wm_life.py"]),
    ("a waiting flight written to the wrong plane (4.6)",
     "apps/wingman/wm_host.lua", "if sum.model ~= key() then", "if false then",
     ["tools/build.py", "wingman", "&&", "harness/wm_life.py"]),
    ("the flight in the air written as a lost one (4.6)",
     "apps/wingman/wm_host.lua", " and not (slot == S.slot and F.current()) then", " then",
     ["tools/build.py", "wingman", "&&", "harness/wm_life.py"]),
    ("a fuel dropout hides Fuel critical (4.6)",
     "apps/wingman/wm_phase.lua", "    if not fresh and G.ml and not noReading(", "    if false and not noReading(",
     ["tools/build.py", "wingman", "&&", "harness/wm_life.py"]),
    ("a reading's page stays over the Flight screen (4.6)",
     "apps/wingman/wm_screens.lua", 'if not (ph and ph.phase() == "flight") then return v end', "if true then return v end",
     ["tools/build.py", "wingman", "&&", "harness/wm_life.py"]),
    ("settings lose their rows where Ethos has no groups (4.6)",
     "apps/wingman/wm_settings.lua", '    return form.addLine((panel and "" or "  ") .. text)', '    if panel then return form.addLine(text) end',
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("another plane's figures mix two sensors (4.6)",
     "apps/wingman/wm_detail.lua", "    if m then j.stop[m] = true end\n", "",
     ["tools/build.py", "wingman", "&&", "harness/wm_smoke.py", "--dist"]),
    ("a page that walks the whole flight log for every bar (4.6)",
     "apps/wingman/wm_host.lua", "core.flightNumberAt(t.ts, at)", "core.flightNumberAt(t.ts)",
     ["tools/build.py", "wingman", "&&", "qa/budget/wm_4f.py"]),
]


def run_cmd(cwd, cmd):
    """Runs 'a.py && b.py' style chains; returns the exit code of the first failure."""
    parts, cur = [], []
    for c in cmd:
        if c == "&&":
            parts.append(cur); cur = []
        else:
            cur.append(c)
    parts.append(cur)
    for p in parts:
        r = subprocess.run([PY] + p, cwd=cwd, capture_output=True, text=True, env=dict(os.environ, TZ="UTC"))
        if r.returncode != 0:
            return r.returncode, p[0]
    return 0, ""


def main():
    if "--list" in sys.argv:
        for p in PLANTS:
            print("-", p[0], "->", " ".join(p[4]))
        return
    bad = 0
    for name, rel, find, repl, cmd in PLANTS:
        tmp = tempfile.mkdtemp(prefix="selftest-")
        for d in ("Wingman", "apps", "shared", "build", "harness", "qa", "tools", "template", "copy", "design", ".tools"):
            if os.path.isdir(os.path.join(ROOT, d)):
                shutil.copytree(os.path.join(ROOT, d), os.path.join(tmp, d),
                                ignore=shutil.ignore_patterns("out", "logs", "__pycache__", "luals"))
        path = os.path.join(tmp, rel)
        text = open(path, encoding="utf-8").read()
        if find is None:                       # None: put the bug at the top of the file
            find, repl = text[:0] + text.split("\n", 1)[0] + "\n", repl + text.split("\n", 1)[0] + "\n"
        n = text.count(find)
        if n != 1:
            print("BROKEN  %s: the planting point occurs %d times in %s (update qa/selftest.py)" % (name, n, rel))
            bad += 1
            shutil.rmtree(tmp)
            continue
        open(path, "w", encoding="utf-8").write(text.replace(find, repl))
        code, who = run_cmd(tmp, cmd)
        if code != 0:
            print("red     %s  (%s caught it)" % (name, who))
        else:
            print("GREEN   %s: %s did NOT catch it" % (name, " ".join(cmd)))
            bad += 1
        shutil.rmtree(tmp)
    print("\n%d planted bugs, %d caught, %d missed" % (len(PLANTS), len(PLANTS) - bad, bad))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
