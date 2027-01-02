#!/usr/bin/env bash
# LuaLS check of a folder with the Ethos definitions (proposed rule 9c).
#   bash tools/luals_check.sh dist/Wingman [Error|Warning]
# Needs tools/setup_dev.sh first. Undefined globals and syntax errors fail it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$(cd "${1:?folder}" && pwd)"; LEVEL="${2:-Warning}"
BIN="$ROOT/.tools/luals/bin/lua-language-server"
[ -x "$BIN" ] || { echo "LuaLS not installed: run tools/setup_dev.sh (or use tools/lua_lint.py)"; exit 2; }
CFG="$(mktemp -t luarc.XXXXXX).json"
python3 - "$ROOT/.luarc.json" "$ROOT/.tools/ethos-lua-definitions/library" "$CFG" <<'PY'
import json, sys
c = json.load(open(sys.argv[1])); c["workspace.library"] = [sys.argv[2]]; c.pop("$schema", None)
json.dump(c, open(sys.argv[3], "w"))
PY
LOG="$(mktemp -d)"
"$BIN" --check="$DIR" --configpath="$CFG" --checklevel="$LEVEL" --logpath="$LOG" | sed 's/\x1b\[[0-9;]*m//g' | grep -v '^\s*>>>' || true
rm -f "$CFG"
REPORT="$LOG/check.json"
if [ -s "$REPORT" ] && [ "$(python3 -c "import json;print(len(json.load(open('$REPORT'))))")" != "0" ]; then exit 1; fi
