#!/usr/bin/env bash
# Builds Wingman from another checkout (git worktree) and copies it out.
#   qa/sim/build_at.sh <checkout> <out dir>      -> <out dir>/Wingman
# Versions before 2027-01-02 have the code at the top of the repo, later ones in dev/.
set -euo pipefail
SRC="$1"; [ -d "$SRC/dev" ] && SRC="$SRC/dev"
mkdir -p "$2"; OUT="$(cd "$2" && pwd)"
( cd "$SRC" && python3 tools/build.py wingman )
rm -rf "$OUT/Wingman"; cp -r "$SRC/dist/Wingman" "$OUT/Wingman"
