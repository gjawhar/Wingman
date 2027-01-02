# Team index: Flight Count family (gas apps)

One page to find every role's kit. Updated 2026-12-21 by product management.

**One checkout holds everything:** branch `claude/project-thread-3fdygo` on github.com/gjawhar/FlightCount (the integration branch, kept by QA). Every path below is relative to that checkout. main is never touched.

## Where the work stands
- Brief v2 and use cases (S-01..S-28, W-01..W-20): under Gihad's review, https://claude.ai/artifact/YQnLWD1J4sVDhi7aU6wgdM
- Open questions for Gihad, one queue, ordered: `team/open-questions.md`
- Gate drills: `team/drill-1.md` (all gates on a Keep counter screen), `team/drill-2.md` (handoffs between threads, Report home, release rehearsal)
- Process, roles, gates and standing rules: project memory process.md

## Roles

| Role | Playbook / SOP | Checklist | Templates and tools | Live docs |
|---|---|---|---|---|
| Product management | `team/pm/README.md`, `team/pm/sop-gate0.md` | Self-check in sop-gate0.md | `team/pm/templates/` (brief, use case, change proposal, release scope); example `team/pm/examples/S-28.md`; `team/pm/roadmap.md`, `decision-log.md`, `evidence-log.md`, `not-doing.md` | Brief + use cases (above) |
| Design | `design/design-system/4-playbook.md` (gate 1, snapshot review) | Mockup checklist in 4-playbook.md | `design/mockup-template.html`, `design/design-system/tokens.json`, `components/` | Design System artifact https://claude.ai/artifact/Lh7RThZG7sFRZwfpm6PKa2 |
| Copywriting | `copy/SOP.md` | `copy/signoff-checklist.md` | `copy/templates/` (README, release notes, About), `copy/tools/copy_width.py`, `copy/strings.csv`, `copy/width-checks.csv`, `copy/glossary.md` | Wording guide https://claude.ai/artifact/LmZq2PL2azY1YBgiGP17sV |
| Build | `build/README.md`, `PRINCIPLES.md`, `MODULE_STANDARD.md`, `DEV_SETUP.md` | `build/CODE_REVIEW.md` | `template/`, `tools/build.py`, `tools/lua_lint.py`, `tools/setup_dev.sh`, `build/BUDGETS.md`, `build/DATA_FORMATS.md`, `build/BEST_PRACTICES_PROPOSAL.md` | Architecture proposal https://claude.ai/artifact/6Zd1EPV64A9n5XZHepFNYh |
| QA | `qa/README.md` (sign-off steps) | `.github/pull_request_template.md` (gates) | `harness/`, `qa/selftest.py`, `qa/snapshot_check.py`, `qa/datasets/`, `qa/sim/run_sim.sh`, `.github/workflows/qa.yml`, `qa/traceability.csv`, `qa/FIELD_TEST_PLAN.md`, `qa/FEEDBACK.md` | QA checklist and test plan https://claude.ai/artifact/BSE6p2M3AacovgdmfhKGuU |

## One command per job (one checkout of claude/project-thread-3fdygo)

| Job | Command | Owner |
|---|---|---|
| Set up tools (first, every new machine or session) | `bash tools/setup_dev.sh` | Build |
| Static check | `python3 tools/lua_lint.py Wingman` | Build |
| Build tools' self-tests | `python3 tools/tests/test_build.py` | Build |
| Build an app or the template | `python3 tools/build.py template --zip` | Build |
| Release ZIP and Suite manifest check | `python3 tools/make_zip.py HEAD <version>` | Build |
| Words fit | `python3 copy/tools/copy_width.py --file copy/width-checks.csv` | Copy |
| Counter harness / whole-widget smoke | `python3 harness/run.py`, `python3 harness/wm_smoke.py` | QA |
| Render + snapshot check | `python3 harness/render.py && python3 qa/render_extra.py && python3 qa/snapshot_check.py` | QA |
| Worst-case datasets | `python3 qa/datasets/gen.py && python3 qa/datasets/verify.py` | QA |
| Self-tests (every check can fail) | `python3 qa/selftest.py` | QA |
| Firmware simulator | GitHub Actions "QA" workflow on every push (X20RS, X20S); on the Mac `qa/sim/run_sim.sh <ethos-tools> X20RS` | QA |
| Everything CI runs | `.github/workflows/qa.yml` | QA |

## Branch plan
- **Integration:** `claude/project-thread-3fdygo` holds every role's kit; QA merges the role branches into it. Read and run from here.
- **Role branches** (cloud sessions can push only their own): PM `claude/project-thread-4d4fc6` (team/), build `claude/project-thread-267wo9`, design `claude/project-thread-76nqbz`, copy `claude/project-thread-kxg4s6`. A role pushes to its branch and tells QA, who integrates.
- **main:** untouched. Nothing goes there without Gihad; releases are published from his Chrome.
