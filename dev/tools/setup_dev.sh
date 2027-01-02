#!/usr/bin/env bash
# Sets up the family repo's dev tools (build role). Safe to run again.
#   bash tools/setup_dev.sh            # Python tools + Ethos definitions (+ LuaLS where downloadable)
# Works on the pilot's Mac, in GitHub Actions and in the Claude cloud container.
# The cloud container cannot download GitHub release assets, so LuaLS is skipped there
# and tools/lua_lint.py (same Ethos definitions) is the static check.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$ROOT/.tools"
DEFS_REPO="https://github.com/flyingeek/ethos-lua-definitions.git"
DEFS_COMMIT="96300d69bf5e7b8e694626d012036b5344476d98"   # pinned 2026-12-21; bump on purpose
LUALS_VERSION="${LUALS_VERSION:-3.15.0}"
mkdir -p "$TOOLS"

echo "== Python tools"
python3 -m pip install -q -r "$ROOT/tools/requirements.txt" || python3 -m pip install -q --user -r "$ROOT/tools/requirements.txt"
python3 -c "import lupa.lua54 as l; v = l.LuaRuntime().eval('_VERSION'); assert v == 'Lua 5.4', v; print('  lupa:', v)"
python3 -c "import luaparser; print('  luaparser: ok')"

echo "== Ethos Lua definitions (flyingeek/ethos-lua-definitions @ ${DEFS_COMMIT:0:7})"
if [ ! -d "$TOOLS/ethos-lua-definitions/.git" ]; then
  git clone -q "$DEFS_REPO" "$TOOLS/ethos-lua-definitions"
fi
git -C "$TOOLS/ethos-lua-definitions" fetch -q origin || true
git -C "$TOOLS/ethos-lua-definitions" checkout -q "$DEFS_COMMIT"
echo "  library: $TOOLS/ethos-lua-definitions/library/ethos.lua"

echo "== LuaLS (lua-language-server $LUALS_VERSION, optional)"
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) PLAT=darwin-arm64 ;; Darwin-x86_64) PLAT=darwin-x64 ;;
  Linux-x86_64) PLAT=linux-x64 ;; Linux-aarch64) PLAT=linux-arm64 ;; *) PLAT="" ;;
esac
LUALS_DIR="$TOOLS/luals"
if [ -x "$LUALS_DIR/bin/lua-language-server" ]; then
  echo "  already installed"
elif [ -n "$PLAT" ]; then
  URL="https://github.com/LuaLS/lua-language-server/releases/download/$LUALS_VERSION/lua-language-server-$LUALS_VERSION-$PLAT.tar.gz"
  mkdir -p "$LUALS_DIR"
  if curl -fsSL "$URL" -o "$TOOLS/luals.tgz" && tar xzf "$TOOLS/luals.tgz" -C "$LUALS_DIR"; then
    rm -f "$TOOLS/luals.tgz"; echo "  installed in $LUALS_DIR"
  else
    rm -rf "$LUALS_DIR" "$TOOLS/luals.tgz"
    echo "  skipped: could not download (expected in the Claude cloud); tools/lua_lint.py covers the checks"
  fi
fi

echo "== Checks"
python3 "$ROOT/tools/tests/test_build.py" | tail -1
python3 "$ROOT/tools/build.py" template | tail -1
echo "Done. Daily commands: see build/DEV_SETUP.md"
