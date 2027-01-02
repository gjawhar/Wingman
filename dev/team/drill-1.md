# Gate drill 1: counter idle screen at 784x294

Run 2026-12-21, 05:26-05:32 UTC, led by product management. A rehearsal: a Keep behaviour that already exists in 3.1.0 walked through every gate with the team's real tools. No app code was written and no behaviour changed.

**Result:** every automatic gate ran green in under 2 minutes of machine time. The waits are all people: Gihad's approvals (gate 0 and gate 1) and the radio-only checks. Two tooling snags cost time (missing Python package, simulator screenshots not reachable from the cloud). Four fixes below.

## The screen
Flight count page, idle state, standard full page 784x294, dark theme: Today, Lifetime with "incl. 12500 earlier", month, year, 12-month chart, last flight line, status line "Trigger LS12 - 10 s delay". Use cases S-06 (counts), S-07.1 (status line), S-08.1 (full page), S-09 (theme).

## Gate by gate

| Gate | Owner | Start-end (UTC) | Time | Evidence | Waited on | Unclear |
|---|---|---|---|---|---|---|
| 0 Use cases | PM | done earlier | 0 min (Keep use cases already written) | Brief v2: S-06, S-07, S-08, S-09 | Gihad's approval of the brief (open) | The idle screen has no use case of its own; it is the sum of S-06/07/08/09. Fine for Keep; QA traces the screen to all four |
| 1 Mockup | Design | 05:26-05:28 (reported by design) | about 2 min | Mockup set at 784x294 and 800x480, both themes, beside the 3.1.0 render; pixel diff 0.02-0.05%, all glyph anti-aliasing; checklist ticked. Design System artifact, section 6-gate1-drill: https://claude.ai/artifact/Lh7RThZG7sFRZwfpm6PKa2 | Gihad's approval ("counter page, idle: same as 3.1.0") | Does a Keep screen need Gihad's mockup approval? Proposed fast lane (queue A5) |
| 2 Words | Copy | 05:26-05:28 | 2 min | team/copy/drill-1-words.md: 14 strings checked, width tool exit 0, one tight (model name 269/290 px), checklist signed | Nothing | Room for the last-flight text differs with or without the report button (Flight Count 450 px, Plane health 201 px); inventory now records both |
| 3 Build on the template | Build | 05:26:05-05:26:11 | 6 s (+ 1 install) | `python3 tools/build.py template --zip`: "build template: OK", dist/FamTemplate-v0.0.1.zip | Fresh container lacked `luaparser`: build.py crashed until `pip install -r tools/requirements.txt` | Nothing to build yet but the template: app code waits for approvals |
| 4 Automatic checks | QA | 05:26:15-05:26:25 local; CI run 05:20:50-05:22:33 | 10 s local, 1 min 43 s CI | harness/run.py 84 checks pass; wm_smoke.py 160 pass; render.py 36 screens, snapshot_check "all 36 screens match qa/snapshots/wingman-3.1.0" (needs render.py first); Actions run 50734512626 green | Nothing | snapshot_check.py crashes if harness/out doesn't exist (run render first) |
| 5 Firmware simulator | QA | CI 05:20:56-05:22:33 | 1 min 21 s (X20RS), 1 min 10 s (X20S) | Actions jobs "Ethos firmware simulator (experimental)" green, artifacts simulator-X20RS / X20S | PM could not open the screenshots: the cloud proxy blocks Actions artifact downloads | Where reviewers in the cloud see sim screenshots (job summary or a branch) |
| 6 QA + PM sign-off | QA, PM | 05:30-05:32 | 2 min | qa/traceability.csv: S-06, S-07 "covered" at 3.1.0 baseline; PM checked S-06.1-.6, S-07.1, S-08.1 against the render | Sim screenshot not viewable by PM (gate 5) | Sign-off on Keep screens is "matches 3.1.0", which the snapshot check already proves |
| 7 Release | Gihad's Chrome | not in drill | | | | |

Lead time for this Keep screen with tools ready: about 15 minutes of team time, plus Gihad's approvals.

## What we change after the drill

1. **Fast lane for Keep screens** (queue A5, for Gihad): a Keep use case with no screen change skips the mockup approval; the render-vs-3.1.0 snapshot is the evidence. Biggest lead-time saving; most of the rewrite is Keep.
2. **Setup first, every session** (build): done in 3c13fa4 on claude/project-thread-267wo9. build.py and lua_lint.py now print the setup command when a package is missing, and DEV_SETUP.md starts with `bash tools/setup_dev.sh`.
3. **Sim screenshots readable from the cloud** (QA): publish them in the Actions job summary or push them to a branch, since artifact downloads are blocked here.
4. **snapshot_check.py runs render.py itself, or says "run render.py first"** (QA).
5. **One checkout** (build + QA): the drill needed four branches checked out side by side. Merge the role kits into QA's branch as the integration branch.

## Owners notified
Build (2, 5), QA (3, 4, 5), design (gate 1 timing next drill), copy (done). Gihad: A5 in open-questions.md.
