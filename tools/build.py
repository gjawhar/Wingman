"""Assembles one family app's radio folder and release ZIP (build role).

    python3 tools/build.py <app>                # apps/<app>/app.json -> dist/<Folder>/ + checks
    python3 tools/build.py <app> --zip          # also dist/<App>-v<version>.zip
    python3 tools/build.py <app> --release TAG  # release checks: TAG = <tagPrefix><version>,
                                                # release notes heading names the version, ZIP built
    python3 tools/build.py template             # the template app (template/app/app.json)

Steps (refuses to finish if any fails; see build/README.md):
  1. Read and check app.json (id, name, key <= 7 characters, folder, version, modules).
  2. Assemble dist/<Folder>/: main.lua stamped from template/main.lua.in, app.lua
     (id, name, version, commit, module lists), and a copy of each listed module.
     Nothing unlisted goes in. Radio file names must be unique and carry their
     layer's prefix (lib_, cnt_, ui_ for shared/; the app's own prefix for its files).
  3. Static checks on the folder: compiles with real Lua 5.4 (lupa), tools/lua_lint.py.
  4. Load check under lupa: main.lua's registration loads no module and opens no file;
     the first create loads every core module and no lazy one.
  5. Optional ZIP with the FrSky Suite rules from tools/make_zip.py.

The harness and the simulator run against dist/, never against the source tree.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

try:
    import lua_lint  # noqa: E402
    import lupa.lua54  # noqa: E402,F401
except ImportError as e:  # a fresh machine: say how to fix it instead of a traceback
    sys.exit("build: missing Python package (%s). Run: bash tools/setup_dev.sh\n"
             "   or: python3 -m pip install -r tools/requirements.txt" % e.name)
import make_zip  # noqa: E402  (validate() holds the FrSky Suite rules)

KEY_RX = re.compile(r"^[a-zA-Z0-9]{1,7}$")          # Ethos: max 7 characters (BEST_PRACTICES 10)
FOLDER_RX = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$")
ID_RX = re.compile(r"^[a-z][a-z0-9]{1,31}$")
VERSION_RX = re.compile(r"^\d+\.\d+\.\d+$")
SHARED_PREFIX = {"shared/lib/": "lib_", "shared/counter/": "cnt_", "shared/ui/": "ui_"}
RESERVED = {"main.lua", "app.lua"}
CREATE_LIMIT = 3000   # VM instructions for create, module load included (BUDGETS.md)


class BuildError(Exception):
    pass


def app_json_path(app):
    if app == "template":
        return os.path.join(ROOT, "template", "app", "app.json")
    return os.path.join(ROOT, "apps", app, "app.json")


def load_app(app):
    p = app_json_path(app)
    if not os.path.exists(p):
        raise BuildError("no app.json for '%s' (%s)" % (app, os.path.relpath(p, ROOT)))
    with open(p, encoding="utf-8") as f:
        a = json.load(f)
    bad = []
    for field in ("id", "name", "key", "folder", "version", "tagPrefix", "modules"):
        if field not in a:
            bad.append("missing " + field)
    if bad:
        raise BuildError("app.json: " + "; ".join(bad))
    if not ID_RX.match(a["id"]): bad.append("id must be lower-case letters and digits")
    if not KEY_RX.match(a["key"]): bad.append("key must be 1-7 letters or digits (Ethos limit)")
    if not FOLDER_RX.match(a["folder"]): bad.append("folder name not allowed by FrSky Suite")
    if not VERSION_RX.match(a["version"]): bad.append("version must be X.Y.Z")
    if len(a.get("introduction", "")) > 1024: bad.append("introduction longer than 1024 (FrSky Suite)")
    mods = a["modules"]
    if not isinstance(mods.get("core"), list) or not mods["core"]: bad.append("modules.core must list at least one file")
    if bad:
        raise BuildError("app.json: " + "; ".join(bad))
    a["_dir"] = os.path.dirname(p)
    return a


def module_files(a):
    """(source path, radio name, lazy?) for every listed module, with the layer checks."""
    out, seen, bad = [], {}, []
    app_rel = os.path.relpath(a["_dir"], ROOT).replace(os.sep, "/") + "/"
    prefix = a.get("prefix")
    for lazy, lst in ((False, a["modules"].get("core", [])), (True, a["modules"].get("lazy", []))):
        for rel in lst:
            src = os.path.join(ROOT, rel)
            name = os.path.basename(rel)
            if not os.path.isfile(src):
                bad.append("listed module missing: " + rel)
                continue
            if not name.endswith(".lua"):
                bad.append("not a .lua file: " + rel)
            if name in RESERVED:
                bad.append("%s is written by the build, not listed" % name)
            if name in seen:
                bad.append("radio file name used twice: %s (%s, %s)" % (name, seen[name], rel))
            seen[name] = rel
            for d, p in SHARED_PREFIX.items():
                if rel.startswith(d) and not name.startswith(p):
                    bad.append("%s must start with %s" % (rel, p))
            if rel.startswith(app_rel) and prefix and not name.startswith(prefix):
                bad.append("%s must start with the app prefix %s" % (rel, prefix))
            if not (rel.startswith("shared/") or rel.startswith(app_rel)):
                bad.append("%s is neither shared nor this app's" % rel)
            out.append((src, name, lazy))
    if bad:
        raise BuildError("modules: " + "; ".join(bad))
    return out


def git_commit():
    try:
        return subprocess.run(["git", "-C", ROOT, "rev-parse", "--short", "HEAD"], check=True,
                              capture_output=True, text=True).stdout.strip()
    except Exception:
        return "unknown"


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def assemble(a, files, out_root):
    dest = os.path.join(out_root, a["folder"])
    if os.path.isdir(dest):
        shutil.rmtree(dest)
    os.makedirs(dest)
    with open(os.path.join(ROOT, "template", "main.lua.in"), encoding="utf-8") as f:
        main = f.read()
    for k, v in (("APP_ID", a["id"]), ("KEY", a["key"]), ("NAME", a["name"]), ("FOLDER", a["folder"])):
        main = main.replace("@@%s@@" % k, v)
    if "@@" in main:
        raise BuildError("main.lua.in has an unstamped placeholder")
    with open(os.path.join(dest, "main.lua"), "w", encoding="utf-8") as f:
        f.write(main)
    core = [n for _, n, lazy in files if not lazy]
    lazy = [n for _, n, lz in files if lz]
    app_lua = (
        "-- Written by tools/build.py: identity and module list. Do not edit.\n"
        "return {\n"
        "  id = %s, name = %s, version = %s, commit = %s,\n"
        "  core = { %s },\n"
        "  lazy = { %s },\n"
        "}\n" % (lua_str(a["id"]), lua_str(a["name"]), lua_str(a["version"]), lua_str(git_commit()),
                 ", ".join(lua_str(n) for n in core), ", ".join(lua_str(n) for n in lazy)))
    with open(os.path.join(dest, "app.lua"), "w", encoding="utf-8") as f:
        f.write(app_lua)
    for src, name, _ in files:
        shutil.copyfile(src, os.path.join(dest, name))
    return dest


LOAD_CHECK = r"""
local dir, appId, lazyName = ...
local opened, registered = {}, nil
local realOpen, realLoadfile = io.open, loadfile
io.open = function(p, m) opened[#opened + 1] = p return realOpen(p, m) end
local loads = {}
loadfile = function(p, ...)
  local base = string.match(p, "([^/:]+)$")
  loads[#loads + 1] = base
  -- the radio's absolute folders do not exist here; the relative path is the build folder
  if string.find(p, "^/scripts/") or string.find(p, "^SCRIPTS:") then return nil, "no such file" end
  return realLoadfile(dir .. "/" .. p, ...)
end
local function noop() end
lcd = setmetatable({ RGB = function() return 0 end, getWindowSize = function() return 784, 294 end },
                   { __index = function() return noop end })
form = setmetatable({}, { __index = function() return noop end })
system = { registerWidget = function(t) registered = t end }
storage = { read = noop, write = noop }
-- a loaded model, as on the radio (the counter binds to it in create)
model = { name = function() return "Load check" end, path = function() return "loadcheck.bin" end,
          id = function() return { 0 } end }
FONT_XS = 0
local chunk = assert(realLoadfile(dir .. "/main.lua"))
local m = chunk()
m.init()
local result = { registered = registered ~= nil, key = registered and registered.key,
                 bootLoads = #loads, bootOpens = #opened }
local count = 0
debug.sethook(function() count = count + 1 end, "", 1)
local widget = registered.create()
debug.sethook()
result.createInstr = count
local snapshot = {}
for i = 1, #loads do snapshot[i] = loads[i] end
result.createLoads = snapshot
result.loadError = m.loadError
result.lastError = m.lastError
registered.wakeup(widget)
registered.paint(widget)
result.lastErrorAfterPaint = m.lastError
result.nilSafe = pcall(function()
  registered.wakeup(nil); registered.paint(nil); registered.event(nil, 0, 0)
  registered.configure(nil); registered.read(nil); registered.write(nil)
end)
if lazyName then
  local before = #loads
  local mods = m.M
  -- an app may load its lazy modules in the first wakeup (Wingman's assistant): then
  -- need() must find it loaded and load nothing more
  local already = mods ~= nil and mods.loaded ~= nil and mods.loaded[string.gsub(lazyName, "%.lua$", "")] == true
  local want = already and before or before + 1
  result.lazyLoaded = mods ~= nil and mods.need(lazyName) == true and #loads == want
  result.lazyCached = mods ~= nil and mods.need(lazyName) == true and #loads == want
end
return result
"""


def lua54():
    """Ethos runs Lua 5.4; plain `import lupa` gives the newest Lua lupa bundles (5.5 in lupa 2.9)."""
    import lupa.lua54 as lupa54
    return lupa54


def load_check(dest, a, files):
    lupa = lua54()
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    bad = []
    for _, name, _ in files:
        ok = lua.eval("function(p) local f, e = loadfile(p) return f ~= nil, e end")(os.path.join(dest, name))
        if not ok[0]:
            bad.append("does not compile: %s: %s" % (name, ok[1]))
    for n in ("main.lua", "app.lua"):
        ok = lua.eval("function(p) local f, e = loadfile(p) return f ~= nil, e end")(os.path.join(dest, n))
        if not ok[0]:
            bad.append("does not compile: %s: %s" % (n, ok[1]))
    if bad:
        return bad
    lua2 = lupa.LuaRuntime(unpack_returned_tuples=True)
    lazy_first = next((n for _, n, lz in files if lz), None)
    r = lua2.execute(LOAD_CHECK, dest, a["id"], lazy_first)
    if not r["registered"]:
        return ["main.lua did not register a widget"]
    if r["key"] != a["key"]:
        bad.append("registered key %s, app.json says %s" % (r["key"], a["key"]))
    if r["bootLoads"] or r["bootOpens"]:
        bad.append("power-up loaded %d file(s) and opened %d: main.lua must load nothing (BEST_PRACTICES 4b)"
                   % (r["bootLoads"], r["bootOpens"]))
    loaded = [r["createLoads"][i] for i in range(1, len(r["createLoads"]) + 1)]
    want_core = [n for _, n, lz in files if not lz]
    lazy = [n for _, n, lz in files if lz]
    for n in want_core:
        if n not in loaded:
            bad.append("first create did not load core module " + n)
    for n in lazy:
        if n in loaded:
            bad.append("lazy module %s loaded at create" % n)
    if lazy_first and not r["lazyLoaded"]:
        bad.append("M.need did not load lazy module " + lazy_first)
    if lazy_first and not r["lazyCached"]:
        bad.append("M.need loaded %s a second time" % lazy_first)
    if not r["nilSafe"]:
        bad.append("a callback called with a nil widget threw (proposed 3b)")
    if r["createInstr"] > CREATE_LIMIT:
        bad.append("create took %d VM instructions, limit %d (BUDGETS.md)" % (r["createInstr"], CREATE_LIMIT))
    if r["loadError"]:
        bad.append("load error: " + str(r["loadError"]))
    if r["lastError"] or r["lastErrorAfterPaint"]:
        bad.append("callback error: " + str(r["lastError"] or r["lastErrorAfterPaint"]))
    return bad


def make_zip_file(a, dest, out_root):
    folder = a["folder"]
    names = sorted(os.listdir(dest))
    files = ["%s/%s" % (folder, n) for n in names]
    m = {"manifestVersion": 1, "name": a["name"], "key": a["key"], "version": a["version"], "folder": folder,
         "files": files, "introduction": a.get("introduction", "")}
    if a.get("releasesUrl"):
        m["releaseNotes"] = {"format": "markdown",
                             "content": "See %s for what changed in %s." % (a["releasesUrl"], a["version"])}
    out = os.path.join(out_root, "%s-v%s.zip" % (a.get("zipName", folder), a["version"]))
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(make_zip.MANIFEST, json.dumps(m, indent=2) + "\n")
        for n in names:
            z.write(os.path.join(dest, n), "%s/%s" % (folder, n))
    zn = zipfile.ZipFile(out).namelist()
    problems = make_zip.validate(json.loads(zipfile.ZipFile(out).read(make_zip.MANIFEST)), zn)
    return out, problems


def release_checks(a, tag):
    bad = []
    want = a["tagPrefix"] + a["version"]
    if tag != want:
        bad.append("tag %s, app.json says %s" % (tag, want))
    notes = os.path.join(a["_dir"], "RELEASE_NOTES.md")
    if not os.path.exists(notes):
        bad.append("no RELEASE_NOTES.md beside app.json")
    else:
        with open(notes, encoding="utf-8") as f:
            head = next((l for l in f if l.startswith("#")), "")
        if a["version"] not in head:
            bad.append("RELEASE_NOTES.md first heading does not name %s" % a["version"])
    if a.get("releasable") is False:
        bad.append("app.json marks this app as not releasable")
    return bad


def build(app, out_root=None, want_zip=False, tag=None, quiet=False):
    out_root = out_root or os.path.join(ROOT, "dist")
    os.makedirs(out_root, exist_ok=True)
    say = (lambda *x: None) if quiet else print
    a = load_app(app)
    files = module_files(a)
    dest = assemble(a, files, out_root)
    say("assembled %s (%d modules + main.lua, app.lua)" % (os.path.relpath(dest, ROOT), len(files)))
    say("create: %d VM instructions (limit %d)" % (create_instructions(dest, a, files), CREATE_LIMIT))
    problems = lua_lint.lint([dest], quiet=True)
    problems += load_check(dest, a, files)
    if tag:
        problems += release_checks(a, tag)
    zpath = None
    if want_zip or tag:
        zpath, zp = make_zip_file(a, dest, out_root)
        problems += ["ZIP: " + p for p in zp]
        say("zip %s" % os.path.relpath(zpath, ROOT))
    return dest, zpath, problems


def create_instructions(dest, a, files):
    """VM instructions the first create costs (loader + core modules + app create)."""
    lua = lua54().LuaRuntime(unpack_returned_tuples=True)
    lazy_first = next((n for _, n, lz in files if lz), None)
    return lua.execute(LOAD_CHECK, dest, a["id"], lazy_first)["createInstr"]


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 2
    app = argv[0]
    tag = argv[argv.index("--release") + 1] if "--release" in argv else None
    try:
        dest, zpath, problems = build(app, want_zip="--zip" in argv, tag=tag)
    except BuildError as e:
        print("build: REFUSED: %s" % e)
        return 1
    for p in problems:
        print("  " + p)
    print("build %s:" % app, "OK" if not problems else "%d problem(s)" % len(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
