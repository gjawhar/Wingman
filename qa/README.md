# QA playbook (Flight Count family)

QA's charter: nothing ships that hasn't been proven at worst case on real firmware.
The full plan, with the reasons, is the [QA checklist and test plan](https://claude.ai/artifact/BSE6p2M3AacovgdmfhKGuU).
This file is the day-to-day procedure. It applies to every PR and release of every family app.

## One command per job

| Job | Command | Pass means |
| --- | --- | --- |
| Everything CI runs | see `.github/workflows/qa.yml` | All green on the last push |
| Setup (one command, everywhere) | `bash tools/setup_dev.sh` (build's) | lupa on Lua 5.4, luaparser, Ethos definitions, LuaLS where downloadable |
| Static check (the one checker) | `python3 tools/lua_lint.py Wingman` (build's) | No undefined name, global write, banned I/O or syntax error |
| Build tools' tests | `python3 tools/tests/test_build.py` | Every check passes |
| Template assembles | `python3 tools/build.py template` | "build template: OK" |
| Words fit | `python3 copy/tools/copy_width.py --file copy/width-checks.csv` | No row over its room |
| Counter harness | `python3 harness/run.py` | Every check passes (84 on 3.1.0) |
| Whole-widget smoke | `python3 harness/wm_smoke.py` | Every check passes; budgets printed |
| Assistant replay | `python3 harness/wm_replay.py [harness/logs/skywing]` | Synthetic scenarios pass (logs: Mac only) |
| Render | `python3 harness/render.py && python3 qa/render_extra.py` | 53 SVGs in harness/out (design's extra shots included) |
| Snapshots | `python3 qa/snapshot_check.py` | Every screen matches qa/snapshots/<set>, the one source of truth for 3.1.0 renders (design's copy retired 2026-12-21) |
| Worst-case datasets | `python3 qa/datasets/gen.py && python3 qa/datasets/verify.py` | Every model shows its expected counts |
| Self-tests | `python3 qa/selftest.py` | Every planted bug turns its check red |
| Firmware simulator | `qa/sim/run_sim.sh <ethos-tools> X20RS Wingman qa/datasets/out/shaped_like_gihad` | Exit 0: core binds, OCR test turns the assistant on by touch, Report drawn, no Lua error in the log |
| Release ZIP | `python3 tools/make_zip.py HEAD <version>` | "FrSky Suite manifest check: OK" |

Setup anywhere: `bash tools/setup_dev.sh`, and `TZ=UTC` for the datasets. harness/globals.py is retired in favour of
lua_lint (it only saw calls, so a typo like `sytem.x` passed). Simulator: Node 18+ and a clone of
[FrSkyRC/ethos-tools](https://github.com/FrSkyRC/ethos-tools) (the cloud container can't download the simulator;
GitHub Actions and Gihad's Mac can, see MAC_SETUP.md).

## Integration branch and routine

`claude/project-thread-3fdygo` (QA's branch) is the team's integration branch. Every role keeps working on its own
`claude/*` branch (each thread can push only its own); QA merges them here so CI tests the whole team's work together.
Nothing goes to main: Gihad merges to main himself, from a PR, after the gates.

| Branch | Role |
| --- | --- |
| claude/project-thread-4d4fc6 | Product management |
| claude/project-thread-76nqbz | Design |
| claude/project-thread-kxg4s6 | Copywriting |
| claude/project-thread-267wo9 | Build |
| claude/project-thread-3fdygo | QA, and the integration branch |

**Who and when.** QA merges. A role tells QA "pushed <commit>" when it finishes a piece of work (a "done" message to
the coordinator counts); QA merges that branch within the hour, and also sweeps all four before any sign-off or rehearsal:

```
for b in 4d4fc6 76nqbz kxg4s6 267wo9; do
  git fetch origin claude/project-thread-$b && git merge --no-edit origin/claude/project-thread-$b
done
bash tools/setup_dev.sh && python3 qa/selftest.py   # then push; CI runs everything
```

**A merge conflicts.** Folders have owners: product/ team/ (PM), design/ (design), copy/ (copywriting), build/ tools/
template/ (build), qa/ harness/ .github/ (QA). QA resolves a conflict only in its own folders or a shared file such as
.gitignore (keep both sides). A conflict inside another role's folder: QA keeps the integration branch's version,
finishes the merge, and messages the owner with the file and both versions; the owner fixes it on their branch and QA
merges again. Moved or deleted files follow the owner of the destination folder (example 2026-12-21: design retired
its render copy into qa/snapshots; QA kept the snapshots and design's pointer README).

**A merge turns CI red.** QA reads the failing step and its self-test. If the cause is in a role's folder, QA reverts
that merge on the integration branch (`git revert -m 1 <merge>`), pushes so the branch is green again, and messages the
owner with the failing step and output; the owner fixes it on their branch. If the cause is a QA check that is wrong
(a planted bug's anchor moved, a snapshot that design signed off), QA fixes the check in the same push. The
integration branch is never left red overnight.

## Reading simulator runs from the cloud

Cloud sessions can't download Actions artifacts (the proxy blocks the storage host), so the simulator job also writes its
summary and small copies of its screenshots into the job's annotations. `python3 qa/sim/notes_to_shots.py <commit sha>`
prints the summary and rebuilds the screenshots into qa-sim-shots/. Gihad and anyone in a browser can use the run's
artifacts directly.

## Signing off a PR

1. Read the PR's links: use cases approved by Gihad, mockup approved by Gihad, words signed off by copywriting.
   A missing gate blocks the PR; say which one.
2. CI green on the last push. When the firmware simulator runs (Gihad, 2026-12-22):
   - Small wording or layout changes: the quick checks only, then straight onto Gihad's radio to try.
   - Changes to settings, saved data or how flights are recorded: the simulator runs before anything goes on
     his radio. `qa/sim/needs_sim.py` decides this from the files changed (its DATA_PATHS list) and prints why.
   - Every release: one full simulator run on the final head. Push it with `[release]` in the commit message,
     label the PR `release`, or start the workflow by hand. QA's release sign-off links that run.
   - Anyone can force a run with `[sim]` in the commit message or the `sim` label.
   When the simulator runs, it blocks like the checks job. A red run caused by GitHub or the simulator download,
   not the app, is re-run once and explained on the PR.
3. Paste the numbers from `qa/budget/wm_4f.py` (worst-case datasets) and the smoke run: create, heaviest boot,
   idle and flight wakeup, every paint, settings. Limits are BEST_PRACTICES 4f: create 3k, wakeup 5k steady and
   10k any tick, paint 10k, event 3k, settings 8k. QA checks each number against 4f itself; a green CI is not
   enough (2026-12-22: the smoke test still carried pre-4f limits and its own small history, so a 14k boot
   wakeup and a 10.6k detail paint passed).
4. Screens: any changed SVG needs design's sign-off and an updated snapshot set in the same PR
   (`python3 qa/snapshot_check.py --update`, commit qa/snapshots/).
5. Tick the touched acceptance criteria in `qa/traceability.csv` with the test that proves each.
6. The PR template (`.github/pull_request_template.md`) walks every gate; QA fills lines 4 to 6 and checks the others are filled.
7. Post the sign-off on the PR as one comment: checklist, numbers, screenshots, and "QA: pass" or "QA: blocked (why)".

## Adding a check

Every new check comes with a planted bug in `qa/selftest.py` that turns it red. A check nobody has seen fail guards
nothing: on 2026-12-21 the first self-test run found three checks that could not fail (two widgets counting twice,
a cylinder step that never flags, unknown globals), fixed the first two, and narrowed the third.

## Data rules

The FlightCount repo is public. No real flight data, SD logs or diag files from anyone's radio go in git. Real data
lives on Gihad's Mac: the upgrade test on a copy of his FlightCountData, the Skywing replay from his SD logs.
CI uses the generated datasets in `qa/datasets/` (made-up values, deterministic).

What one simulator run does (Ethos 26.2.1, X20RS and X20S):
1. Boot with the dataset seeded, dismiss the first-run dialogs, probe macro (version, fonts, the real core binds).
2. Three layouts (full screen without title, full screen, 2x1), screenshots; firmware font and width measurements.
3. **OCR test** `qa/sim/tests/test_wingman_assistant.py` (FrSky's ethos-tools test framework): the real
   settings form by touch. Path on 26.2.1: the bottom bar's screens tab, "Configure screens", touch the widget,
   the "Widget" form, slow swipes to "Wingman assistant", switch ON. Long touch and long ENTER on the widget do
   not open it (long ENTER is the Home menu). Turning the assistant on rebuilds the form and the page jumps to
   the top, so the test finds the row again before it reads the switch; it never touches blind.
4. **QA fixture pass** (a QA-only copy, never shipped, its diff printed in the notes): assistant on by default,
   stored copy ignored, sensors marked set, live switch on. Data: `qa/datasets/out/report_worst` (drill 2's
   worst case: limit reached, red and yellow steps, Learning, Not enough data, No data, lifetime 1180). Live
   values come from 3.1.0's own simulator replay (`scripts/Wingman/replay.csv`, read only in the simulator).
   No key press after the widget is placed: Enter, Return or a touch dismisses the Live screen. The real switch
   path is step 3.
5. The job is red when the OCR test fails, the log has a Lua error (attempt to, traceback, file:line), the Report
   or Live shot is missing or the core doesn't bind. The firmware's own file log lines are noted, not failed.

## Known gaps (tracked)

- LuaLS itself is not a CI gate yet (lua_lint is); flyingeek/ethos-lua-definitions lacks the Enter key constant
  Wingman uses, and build lists it as a known extra name.
- The harness runs Lua 5.4 through `lupa.lua54` (plain `import lupa` is 5.5, newer than the radio); CI asserts it.
- 3.1.0 reads the whole counter log in create: ~97k instructions under lupa on the 1000-flight `big_log` dataset
  (budget 3k). Fine for today's logs (a few hundred flights), but the rewrite must load in wakeup slices.
  `verify.py --load-budget 3000` will enforce it on the rewrite.
- Ethos 1.6 is not in the simulator (26.2 and newer only): the harness and Gihad's X20RS on 1.6.6 cover it.
- Speech and vibration are checked only in the field.

## Files

| File | What it is |
| --- | --- |
| `selftest.py` | Planted bugs, one per check |
| `snapshot_check.py`, `snapshots/` | Approved screens and the diff check |
| `datasets/gen.py`, `verify.py`, `verify.lua` | Worst-case datasets and their check against the real code |
| `sim/run_sim.sh`, `sim/macros/`, `sim/tests/` | Firmware simulator run, probe and measure macros, OCR test |
| `sim/shots_to_notes.py`, `sim/notes_to_shots.py` | Screenshots through GitHub notes, and back |
| `traceability.csv` | Use case -> tests, status per release |
| `FIELD_TEST_PLAN.md` | What Gihad does on the radio for each release |
| `FEEDBACK.md` | The feedback log and its format |
| `MAC_SETUP.md` | One-time setup on Gihad's Mac |
