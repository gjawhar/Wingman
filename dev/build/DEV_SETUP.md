# Dev environment (build role)

**Step 1 on any fresh machine or container, before any other command:**

```
bash tools/setup_dev.sh
```

It installs and checks:

| Tool | Version | Why |
| --- | --- | --- |
| Python 3 | 3.9+ (tested 3.13) | harness, build, lint, ZIP |
| lupa | 2.9, **Lua 5.4 runtime** (`import lupa.lua54`) | runs the real Lua code. Plain `import lupa` gives Lua 5.5 in lupa 2.9; Ethos is 5.4 |
| luaparser | 4.2.0 | AST for `tools/lua_lint.py` |
| ethos-lua-definitions | flyingeek, pinned commit 96300d6 | Ethos API names for lint and LuaLS |
| LuaLS (lua-language-server) | 3.15.0 | type and undefined-name checks; optional, the lint covers the must-haves |

Everything goes in `.tools/` (git-ignored). Run it again any time; it is idempotent.

## One setup, one static checker (agreed proposal with QA)

- **Setup:** `bash tools/setup_dev.sh` is the one setup command for every role, in the
  cloud, on the Mac and in CI. The simulator's one-time Mac steps stay in QA's
  `qa/MAC_SETUP.md`.
- **Static checker:** `tools/lua_lint.py` (AST with luaparser and the Ethos definitions).
  It catches everything `harness/globals.py` catches (late locals, unknown names, a
  name handed to pcall before its definition) plus what it misses: unknown tables such
  as `sytem.x`, global writes, `f:lines`, `read("*a")`, `require`. On 3.1.0's `Wingman/`
  it reports 0 problems. `harness/globals.py` can retire once CI runs the lint.

## Daily commands

| Task | Command |
| --- | --- |
| Build an app's radio folder and run its checks | `python3 tools/build.py <app>` (`template` works today) |
| Same, plus the release ZIP | `python3 tools/build.py <app> --zip` |
| Release checks (tag, notes, ZIP) | `python3 tools/build.py <app> --release <tag>` |
| Lint any Lua folder | `python3 tools/lua_lint.py <folder>` |
| LuaLS on a folder | `bash tools/luals_check.sh <folder> [Error\|Warning]` |
| Self-tests of the build tools | `python3 tools/tests/test_build.py` |
| 3.1.0 harness (until the family harness exists) | `python3 harness/run.py`, `python3 harness/wm_smoke.py`, `python3 harness/render.py` |

## Where it runs

| Place | Works | Not available |
| --- | --- | --- |
| Claude cloud container | all of the above (checked 2026-12-21) | FrSky's WASM simulator ZIPs (FrSkyRC/ETHOS-Feedback-Community release assets are outside the allowed GitHub scope); `gh` releases and tag pushes |
| Gihad's Mac | all of the above, plus the WASM simulator (QA's sim scripts, Node 18+) | |
| GitHub Actions | all of the above, plus the simulator if CI downloads its ZIP | |

## Known gaps found while setting up

- **Lua 5.4 everywhere.** lupa 2.9's plain `lupa.LuaRuntime()` is Lua 5.5; Ethos is 5.4.
  QA's branch (claude/project-thread-3fdygo) already runs the harness on `lupa.lua54`
  and CI asserts it; the build tools use `lupa.lua54` too.
- **ethos-lua-definitions lacks the Enter and Return key constants** that 3.1.0 uses and
  that work on the radio (`KEY_ENTER_BREAK`; `KEY_RTN_BREAK` is unverified). They are
  listed as extra known names in `tools/lua_lint.py` and `.luarc.json`.

## Editor (optional)

VS Code with the Lua extension (sumneko) reads `.luarc.json` at the repo root, which
points at `.tools/ethos-lua-definitions/library`.
