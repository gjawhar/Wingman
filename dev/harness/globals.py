"""Static check of the widget sources: a call to a name whose `local` declaration
comes LATER in the file is a global lookup at run time (nil on the radio, found
twice in review: resetTracker, counted), and a name that is neither declared in
the file nor a known Ethos / Lua global is a typo. Run: python3 harness/globals.py
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Wingman")

KNOWN = set("""
assert error ipairs pairs next pcall print rawget rawset select setmetatable getmetatable tonumber tostring type
unpack require loadfile load dofile math string table os io debug utf8 _G _ENV _VERSION collectgarbage
lcd system form storage model UNIT_CELSIUS UNIT_FAHRENHEIT UNIT_VOLT UNIT_RPM UNIT_PERCENT UNIT_DB
CATEGORY_TELEMETRY_SENSOR CATEGORY_ANALOG CATEGORY_SYSTEM_EVENT CATEGORY_SWITCH CATEGORY_LOGIC_SWITCH CATEGORY_FLIGHT CATEGORY_MODEL
TELEMETRY_ACTIVE EVT_KEY EVT_TOUCH KEY_ENTER_BREAK KEY_EXIT_BREAK KEY_RTN_BREAK KEY_ROTARY_LEFT KEY_ROTARY_RIGHT
TOUCH_START TOUCH_END TEXT_LEFT TEXT_RIGHT TEXT_CENTERED DOTTED SOLID
FONT_XS FONT_XS_BOLD FONT_S FONT_S_BOLD FONT_STD FONT_BOLD FONT_L FONT_L_BOLD FONT_XL FONT_XXL FONT_XXL_BOLD FONT_XL_BOLD
BOLD CENTERED RIGHT LEFT
""".split())

DECL = re.compile(r"^\s*local\s+(?:function\s+(\w+)|([\w\s,]+?)\s*(?:=|$))")
FUNC = re.compile(r"^\s*function\s+(\w+)\s*\(")          # global function definitions
PARAMS = re.compile(r"function\s*[\w.:]*\s*\(([^)]*)\)")
CALL = re.compile(r"(?<![\w.:])([A-Za-z_]\w*)\s*\(")
# a bare name handed to pcall is looked up like a call, and pcall(nil) fails SILENTLY
# (2026-11-25: liteTick was declared below the wakeup that passed it to pcall)
PCALL = re.compile(r"\bpcall\(\s*([A-Za-z_]\w*)\s*[,)]")
STRING = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|\[\[.*?\]\]')
COMMENT = re.compile(r"--.*$")

def strip(line):
    line = STRING.sub('""', line)
    return COMMENT.sub("", line)

def check(path):
    problems = []
    lines = [strip(l) for l in open(path, encoding="utf-8")]
    declared = {}          # name -> first line declared (local, param, loop var, global function)
    for no, line in enumerate(lines, 1):
        m = DECL.match(line)
        if m:
            names = [m.group(1)] if m.group(1) else [n.strip() for n in m.group(2).split(",")]
            for n in names:
                if n and n not in declared: declared[n] = no
        m = FUNC.match(line)
        if m and m.group(1) not in declared: declared[m.group(1)] = no
        for m in PARAMS.finditer(line):
            for n in m.group(1).split(","):
                n = n.strip()
                if n and n != "..." and n not in declared: declared[n] = no
        m = re.match(r"^\s*for\s+([\w\s,]+?)\s+(?:=|in)\b", line)
        if m:
            for n in m.group(1).split(","):
                n = n.strip()
                if n and n not in declared: declared[n] = no
    for no, line in enumerate(lines, 1):
        uses = [m.group(1) for m in CALL.finditer(line)] + [m.group(1) for m in PCALL.finditer(line)]
        for name in uses:
            if name in KNOWN or name in ("function", "if", "while", "return", "and", "or", "not", "then", "do", "elseif", "until", "in", "local"):
                continue
            first = declared.get(name)
            if first is None:
                problems.append("%s:%d: '%s' is neither local nor a known global" % (os.path.basename(path), no, name))
            elif first > no:
                # declared later: only fine when a forward `local name` line exists before the use
                fwd = any(re.match(r"^\s*local\s+[\w\s,]*\b%s\b[\w\s,]*$" % name, l) for l in lines[:no])
                if not fwd:
                    problems.append("%s:%d: '%s' is declared local at line %d, after this use (global lookup)" % (os.path.basename(path), no, name, first))
    return problems

def main():
    allp = []
    for f in sorted(os.listdir(SRC)):
        if f.endswith(".lua"): allp += check(os.path.join(SRC, f))
    for p in allp: print("  " + p)
    print("%d problem(s)" % len(allp))
    sys.exit(1 if allp else 0)

if __name__ == "__main__":
    main()
