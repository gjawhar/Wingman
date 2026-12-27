"""Self-tests for tools/build.py and tools/lua_lint.py (proposed rule 9d: every check
plants the bug it guards against and must go red).

    python3 tools/tests/test_build.py
"""
import copy
import json
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.dirname(HERE)
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

import build  # noqa: E402
import lua_lint  # noqa: E402

failures, checks = 0, 0


def check(label, cond, detail=None):
    global failures, checks
    checks += 1
    if cond:
        print("OK   " + label)
    else:
        failures += 1
        print("FAIL " + label + ("" if detail is None else " -- " + str(detail)))


def fresh(tmp):
    a = build.load_app("template")
    files = build.module_files(a)
    dest = build.assemble(a, files, tmp)
    return a, files, dest


def edit(path, fn):
    with open(path, encoding="utf-8") as f:
        s = f.read()
    with open(path, "w", encoding="utf-8") as f:
        f.write(fn(s))


def lint_src(src):
    d = tempfile.mkdtemp()
    p = os.path.join(d, "t.lua")
    with open(p, "w", encoding="utf-8") as f:
        f.write(src)
    probs = lua_lint.lint([p], quiet=True)
    shutil.rmtree(d)
    return probs


with tempfile.TemporaryDirectory() as tmp:
    # the clean template builds with no problem
    dest, zpath, probs = build.build("template", out_root=tmp, want_zip=True, quiet=True)
    check("template builds, loads and zips with no problem", not probs, probs)

    # power-up must load nothing: plant a module load at the top of main.lua
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "main.lua"), lambda s: 'local _early = loadfile("x_app.lua")\n' + s)
    probs = build.load_check(dest, a, files)
    check("a module loaded at power-up is caught", any("power-up" in p for p in probs), probs)

    # power-up must open no file
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "main.lua"), lambda s: 'local _f = io.open("x.csv", "r")\n' + s)
    probs = build.load_check(dest, a, files)
    check("a file opened at power-up is caught", any("power-up" in p for p in probs), probs)

    # a lazy module must not load at create
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_app.lua"),
         lambda s: s.replace("M.x = X", 'M.x = X\n  M.need("x_later.lua")'))
    probs = build.load_check(dest, a, files)
    check("a lazy module loaded at create is caught", any("lazy module" in p for p in probs), probs)

    # an app may load a lazy module in its first wakeup (Wingman's assistant): accepted
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_app.lua"),
         lambda s: s.replace("wakeup = function(widget) end", 'wakeup = function(widget) M.need("x_later.lua") end'))
    probs = build.load_check(dest, a, files)
    check("a lazy module loaded in the first wakeup is accepted", not probs, probs)

    # ...but loading it in create as well still goes red
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_app.lua"),
         lambda s: s.replace("wakeup = function(widget) end", 'wakeup = function(widget) M.need("x_later.lua") end')
                    .replace("M.x = X", 'M.x = X\n  M.need("x_later.lua")'))
    probs = build.load_check(dest, a, files)
    check("a lazy module loaded at create is caught even if wakeup loads it too",
          any("lazy module" in p for p in probs), probs)

    # a callback that cannot take a nil widget is caught
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "main.lua"), lambda s: s.replace("local function paint(widget)\n  if widget == nil then return end", "local function paint(widget)\n  local _ = widget.x"))
    probs = build.load_check(dest, a, files)
    check("a nil widget that crashes a callback is caught", any("nil widget" in p for p in probs), probs)

    # create over its budget is caught
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_app.lua"), lambda s: s.replace("S.createdAt = S.createdAt or os.time()",
                                                              "S.createdAt = S.createdAt or os.time()\n      for i = 1, 2000 do S.n = i end"))
    probs = build.load_check(dest, a, files)
    check("a create over 3k instructions is caught", any("create took" in p for p in probs), probs)

    # a lazy module that will not load is reported
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_later.lua"), lambda s: s.replace("return function(M)", 'return function(M)\n  error("lazyboom")'))
    probs = build.load_check(dest, a, files)
    check("a lazy module that cannot load is caught", any("did not load lazy" in p for p in probs), probs)

    # a folder whose app.lua names another app is refused (sibling family app, rule 12b)
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "app.lua"), lambda s: s.replace('id = "template"', 'id = "wingman"'))
    probs = build.load_check(dest, a, files)
    check("another app's app.lua is refused by the loader", any("not this app" in p for p in probs), probs)

    # a module that throws while loading shows as a load error, not a crash
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_app.lua"), lambda s: s.replace("local X = {}", 'local X = {}\n  error("boom")'))
    probs = build.load_check(dest, a, files)
    check("a module that fails to load is reported with its reason", any("boom" in p for p in probs), probs)

    # a callback error is reported
    a, files, dest = fresh(tmp)
    edit(os.path.join(dest, "x_app.lua"), lambda s: s.replace("wakeup = function(widget) end",
                                                              'wakeup = function(widget) error("tick") end'))
    probs = build.load_check(dest, a, files)
    check("a wakeup error is reported", any("tick" in p for p in probs), probs)

    # app.json rules
    a0 = build.load_app("template")
    for label, mutate, word in (
        ("an 8-character key is refused", lambda a: a.update(key="abcdefgh"), "key"),
        ("a bad version is refused", lambda a: a.update(version="4.0"), "version"),
        ("a missing module list is refused", lambda a: a["modules"].update(core=[]), "modules.core"),
    ):
        a = copy.deepcopy(a0)
        mutate(a)
        p = os.path.join(tmp, "app.json")
        with open(p, "w") as f:
            json.dump({k: v for k, v in a.items() if k != "_dir"}, f)
        orig = build.app_json_path
        build.app_json_path = lambda app, p=p: p
        try:
            build.load_app("x")
            check(label, False, "accepted")
        except build.BuildError as e:
            check(label, word in str(e), e)
        finally:
            build.app_json_path = orig

    a = copy.deepcopy(a0)
    a["modules"]["lazy"] = ["template/app/x_app.lua"]
    try:
        build.module_files(a)
        check("a radio file name used twice is refused", False, "accepted")
    except build.BuildError as e:
        check("a radio file name used twice is refused", "twice" in str(e), e)

    a = copy.deepcopy(a0)
    a["modules"]["core"] = ["tools/build.py"]
    try:
        build.module_files(a)
        check("a file outside shared/ and the app is refused", False, "accepted")
    except build.BuildError as e:
        check("a file outside shared/ and the app is refused", "neither shared" in str(e), e)

    # release checks
    a = copy.deepcopy(a0)
    probs = build.release_checks(a, "template-v9.9.9")
    check("a tag that disagrees with app.json is caught", any("tag" in p for p in probs), probs)

# lint self-tests
check("lint: a global write is caught", any("write to global" in p for p in lint_src("x = 1\n")))
check("lint: a function used above its local definition is caught",
      any("unknown name 'later'" in p for p in lint_src("local function a() return later() end\nlocal function later() end\n")))
check("lint: f:lines() is caught", any("lines" in p for p in lint_src("local f = io.open('a')\nfor l in f:lines() do end\n")))
check("lint: read('*a') is caught", any("read" in p for p in lint_src("local f = io.open('a')\nlocal s = f:read('*a')\n")))
check("lint: require is caught", any("require" in p for p in lint_src("local m = require('x')\n")))
check("lint: a global function is caught", any("global function" in p for p in lint_src("function g() end\n")))
check("lint: a typo in an Ethos name is caught", any("lcdd" in p for p in lint_src("lcdd.drawText(1, 1, 'x')\n")))
check("lint: clean module code passes",
      not lint_src("return function(M)\n  local X = {}\n  M.x = X\n  function X.f(a) return lcd.RGB(a, 0, 0) end\nend\n"))
check("lint: an unknown Ethos table (sytem.x) is caught", any("sytem" in p for p in lint_src("local v = sytem.getVersion()\n")))
check("lint: a syntax error is caught", any("syntax" in p for p in lint_src("local x = = 1\n")))

print("%d checks, %d failed" % (checks, failures))
sys.exit(1 if failures else 0)
