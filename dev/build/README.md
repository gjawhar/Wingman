# Build role playbook

Owner: build. Status: proposal, 2026-12-21, revised for the two-repo strategy (Flight
Count here, Wingman in its own repo, no shared code; the FlightCountData spec is the
only link). This folder is copied into each repo; the copies are kept identical, and a
change lands in both as two PRs.

| Document | What it is for |
| --- | --- |
| [PRINCIPLES.md](PRINCIPLES.md) | The ten architecture principles every app follows |
| [MODULE_STANDARD.md](MODULE_STANDARD.md) | File names, module shape, who may touch Ethos, per-callback rules |
| [CODE_REVIEW.md](CODE_REVIEW.md) | Review SOP and the checklist build signs off against |
| [BUDGETS.md](BUDGETS.md) | Hard limits per callback, size, static analysis, with 3.1.0's figures |
| [../FLIGHTCOUNTDATA_SPEC.md](../FLIGHTCOUNTDATA_SPEC.md) | The contract between the two apps: every file in FlightCountData, who may write what, spec 1.0 (identical in both repos) |
| [DEV_SETUP.md](DEV_SETUP.md) | One-command setup and daily commands |
| [RELEASE.md](RELEASE.md) | The one release SOP: versions, build, tags, notes, publish through Gihad's Chrome, rollback |
| [../BEST_PRACTICES.md](../BEST_PRACTICES.md) | The Ethos rulebook, with the 15 additions approved 2026-12-21 (identical in both repos) |

Architecture proposal (the plan these documents serve):
https://claude.ai/artifact/6Zd1EPV64A9n5XZHepFNYh

## Scaffolding in the repo

| Path | What it does today |
| --- | --- |
| `template/main.lua.in` | The one main.lua every app ships: registration, loader with the app-id check, lazy `M.need`, pcall'd callbacks, error paint |
| `template/app/` | The skeleton a new app copies (app.json, a stub app module, a lazy module); no app behaviour |
| `tools/build.py` | Assembles `dist/<Folder>/` from app.json, stamps main.lua, writes app.lua, lints, load-checks under Lua 5.4, builds and validates the ZIP, release checks |
| `tools/lua_lint.py` | Undefined names, global writes, banned I/O, syntax, with the Ethos definitions |
| `tools/luals_check.sh` | LuaLS on a folder with the Ethos definitions |
| `tools/setup_dev.sh` | Installs and checks every tool |
| `tools/tests/test_build.py` | 26 self-tests: each plants a bug the build must catch |
| `probe/FamProbeA`, `probe/FamProbeB` | The radio probe for P1-P4; Gihad's 15-minute steps in `probe/FAMPROBE.md` |
| `build/reviews/` | Code reviews done with CODE_REVIEW.md (first: template/main.lua.in) |

## Gate

Build's gate is code review (CODE_REVIEW.md) plus a green `tools/build.py` for every
app the change touches. QA's gates (CI, simulator, acceptance criteria) follow.
