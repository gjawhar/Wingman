"""Static checks for family Lua files (build role, BEST_PRACTICES 9 and proposed 9c, 12a).

    python3 tools/lua_lint.py <file-or-folder> [...]

Fails (exit 1) on:
  - a syntax error (parsed with luaparser; the build also compiles with real Lua 5.4)
  - a read of a name that is neither local in scope nor a Lua or Ethos global
    (catches typos and a function called above its `local` definition)
  - any write to a global (family apps keep everything in their module table M)
  - banned calls: f:lines(), read("*a")/read("a")/read() without a byte count,
    os.clock() in app logic is allowed only where noted, require()

Ethos globals come from flyingeek/ethos-lua-definitions when tools/setup_dev.sh has
cloned it into .tools/; otherwise from the built-in list below.
"""
import os
import re
import sys

try:
    from luaparser import ast, astnodes
except ImportError:
    sys.exit("lua_lint: luaparser is missing. Run: bash tools/setup_dev.sh\n"
             "   or: python3 -m pip install -r tools/requirements.txt")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFS = os.path.join(ROOT, ".tools", "ethos-lua-definitions", "library", "ethos.lua")

LUA_STD = set("""
assert error ipairs pairs next pcall xpcall print rawget rawset rawequal rawlen select setmetatable
getmetatable tonumber tostring type unpack loadfile load dofile math string table os io utf8 debug
_G _ENV _VERSION collectgarbage coroutine
""".split())

# Fallback when the definitions are not installed (same list as harness/globals.py, widened).
ETHOS_FALLBACK = set("""
lcd system form storage model bluetooth crsf glasses multimodule serial simulator sport
UNIT_CELSIUS UNIT_FAHRENHEIT UNIT_VOLT UNIT_RPM UNIT_PERCENT UNIT_DB
CATEGORY_TELEMETRY_SENSOR CATEGORY_ANALOG CATEGORY_SYSTEM_EVENT CATEGORY_SWITCH CATEGORY_LOGIC_SWITCH
CATEGORY_FLIGHT CATEGORY_MODEL CATEGORY_FUNCTION_SWITCH CATEGORY_ALWAYS_ON CATEGORY_NONE CATEGORY_TIMER
TELEMETRY_ACTIVE EVT_KEY EVT_TOUCH KEY_ENTER_BREAK KEY_EXIT_BREAK KEY_RTN_BREAK KEY_ROTARY_LEFT KEY_ROTARY_RIGHT
KEY_ENTER_LONG KEY_PAGE_UP KEY_PAGE_DOWN TOUCH_START TOUCH_END TOUCH_MOVE TOUCH_LONG
TEXT_LEFT TEXT_RIGHT TEXT_CENTERED DOTTED SOLID
FONT_XS FONT_XS_BOLD FONT_S FONT_S_BOLD FONT_STD FONT_BOLD FONT_L FONT_L_BOLD FONT_XL FONT_XXL FONT_XXL_BOLD FONT_XL_BOLD
BOLD CENTERED RIGHT LEFT
""".split())

# Used by shipped code and working on radios, but missing from ethos-lua-definitions
# (checked 2026-12-21 at commit 96300d6). KEY_RTN_BREAK is unverified: a nil constant
# compares false, so code must not depend on it alone.
ETHOS_EXTRA = set("KEY_ENTER_BREAK KEY_ENTER_FIRST KEY_ENTER_LONG KEY_RTN_BREAK KEY_RTN_FIRST KEY_RTN_LONG".split())

GLOBAL_DEF = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=", re.M)


def ethos_globals():
    if os.path.exists(DEFS):
        with open(DEFS, encoding="utf-8") as f:
            names = set(GLOBAL_DEF.findall(f.read()))
        return names | ETHOS_EXTRA, "ethos-lua-definitions"
    return ETHOS_FALLBACK | ETHOS_EXTRA, "built-in list (run tools/setup_dev.sh for the full definitions)"


BANNED = [
    (re.compile(r":lines\s*\("), "f:lines() throws on Ethos (BEST_PRACTICES 1)"),
    (re.compile(r"""read\(\s*["']\*?a["']\s*\)"""), "read(\"*a\") fails on Ethos: read byte counts (BEST_PRACTICES 1)"),
    (re.compile(r"""[:.]read\(\s*\)"""), "read() without a byte count fails on Ethos (BEST_PRACTICES 1)"),
    (re.compile(r"(?<![\w.])require\s*[\(\"']"), "no require: apps in one Lua state would share package.loaded (proposed 12a)"),
]


class Linter:
    def __init__(self, path, src, known):
        self.path, self.src, self.known = path, src, known
        self.problems = []

    def report(self, node, msg):
        line = getattr(node, "line", None) or "?"
        self.problems.append("%s:%s: %s" % (self.path, line, msg))

    # scope = list of sets, innermost last
    def is_local(self, name, scope):
        return any(name in s for s in scope)

    def read(self, node, scope):
        if isinstance(node, astnodes.Name):
            if not self.is_local(node.id, scope) and node.id not in self.known:
                self.report(node, "unknown name '%s' (typo, or used above its local definition)" % node.id)
            return
        self.visit(node, scope)

    def block(self, body, scope, declare=()):
        inner = scope + [set(declare)]
        stmts = body.body if isinstance(body, astnodes.Block) else body
        for st in stmts or []:
            self.visit(st, inner)
        return inner

    def func(self, node, scope, extra=()):
        names = set(extra)
        for a in node.args or []:
            if isinstance(a, astnodes.Name):
                names.add(a.id)
        self.block(node.body, scope, names)

    def visit(self, node, scope):
        if node is None:
            return
        if isinstance(node, list):
            for n in node:
                self.visit(n, scope)
            return
        if not isinstance(node, astnodes.Node):
            return
        t = type(node).__name__
        if t == "Chunk":
            self.block(node.body, scope)
        elif t == "Block":
            self.block(node, scope)
        elif t == "LocalAssign":
            for v in node.values or []:
                self.read(v, scope)
            for tg in node.targets:
                scope[-1].add(tg.id)
        elif t == "LocalFunction":
            scope[-1].add(node.name.id)
            self.func(node, scope)
        elif t in ("Function", "Method"):
            name = node.name
            if isinstance(name, astnodes.Name):
                if not self.is_local(name.id, scope):
                    self.report(node, "global function '%s': keep it local or in M (proposed 12a)" % name.id)
            else:
                self.visit_target(name, scope)
            self.func(node, scope, ("self",) if t == "Method" else ())
            if t == "Method":
                self.read(node.source, scope)
        elif t == "AnonymousFunction":
            self.func(node, scope)
        elif t == "Assign":
            for v in node.values or []:
                self.read(v, scope)
            for tg in node.targets:
                self.visit_target(tg, scope)
        elif t == "Fornum":
            for e in (node.start, node.stop, node.step):
                if isinstance(e, astnodes.Node):
                    self.read(e, scope)
            self.block(node.body, scope, {node.target.id})
        elif t == "Forin":
            for e in node.iter or []:
                self.read(e, scope)
            self.block(node.body, scope, {tg.id for tg in node.targets})
        elif t == "Repeat":
            inner = self.block(node.body, scope)
            self.read(node.test, inner)
        elif t in ("While", "If", "ElseIf"):
            self.read(node.test, scope)
            self.block(node.body, scope)
            if t != "While" and getattr(node, "orelse", None) is not None:
                orelse = node.orelse
                if isinstance(orelse, astnodes.Block):
                    self.block(orelse, scope)
                else:
                    self.visit(orelse, scope)
        elif t == "Do":
            self.block(node.body, scope)
        elif t == "Name":
            self.read(node, scope)
        elif t == "Index":
            self.read(node.value, scope)
            if node.notation == astnodes.IndexNotation.SQUARE:
                self.read(node.idx, scope)
        elif t == "Invoke":
            self.read(node.source, scope)
            for a in node.args or []:
                self.read(a, scope)
        elif t == "Call":
            self.read(node.func, scope)
            for a in node.args or []:
                self.read(a, scope)
        elif t == "Field":
            if getattr(node, "between_brackets", False):
                self.read(node.key, scope)
            self.read(node.value, scope)
        elif t in ("Goto", "Label", "Break", "Varargs", "Nil", "TrueExpr", "FalseExpr", "Number", "String", "Comment", "SemiColon"):
            return
        else:
            for k, v in vars(node).items():
                if k in ("comments", "_name", "first_token", "last_token", "line", "start_char", "stop_char", "wrapped"):
                    continue
                if isinstance(v, astnodes.Name):
                    self.read(v, scope)
                elif isinstance(v, (astnodes.Node, list)):
                    self.visit(v, scope)

    def visit_target(self, tg, scope):
        if isinstance(tg, astnodes.Name):
            if not self.is_local(tg.id, scope):
                self.report(tg, "write to global '%s' (family apps keep state in M; proposed 12a)" % tg.id)
        elif isinstance(tg, astnodes.Index):
            self.read(tg.value, scope)
            if tg.notation == astnodes.IndexNotation.SQUARE:
                self.read(tg.idx, scope)
        else:
            self.visit(tg, scope)

    def run(self):
        code = "\n".join(re.sub(r"--.*$", "", l) if not l.lstrip().startswith("--[[") else l
                         for l in self.src.splitlines())
        for i, line in enumerate(code.splitlines(), 1):
            for rx, why in BANNED:
                if rx.search(line):
                    self.problems.append("%s:%d: %s" % (self.path, i, why))
        try:
            tree = ast.parse(self.src)
        except Exception as e:  # luaparser raises its own SyntaxException
            self.problems.append("%s: syntax error: %s" % (self.path, str(e).splitlines()[0][:200]))
            return self.problems
        self.visit(tree, [set()])
        return self.problems


def lua_files(paths):
    for p in paths:
        if os.path.isdir(p):
            for d, _, fs in os.walk(p):
                for f in sorted(fs):
                    if f.endswith(".lua"):
                        yield os.path.join(d, f)
        else:
            yield p


def lint(paths, quiet=False):
    names, source = ethos_globals()
    known = LUA_STD | names
    problems = []
    files = list(lua_files(paths))
    for f in files:
        with open(f, encoding="utf-8") as fh:
            problems += Linter(os.path.relpath(f, ROOT), fh.read(), known).run()
    if not quiet:
        print("lua_lint: %d files, Ethos globals from %s" % (len(files), source))
    return problems


if __name__ == "__main__":
    probs = lint(sys.argv[1:] or [os.path.join(ROOT, "Wingman")])
    for p in probs:
        print("  " + p)
    print("lua_lint:", "OK" if not probs else "%d problem(s)" % len(probs))
    sys.exit(1 if probs else 0)
