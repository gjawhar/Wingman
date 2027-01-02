# Gate drill 2: Report home at 800x480, night, with real handoffs and a release rehearsal

Run 2026-12-21, 05:39:54-06:18 UTC, led by product management. Each gate started only when the previous role's message reached its thread. Keep screen (W-10, W-11.2-.5, W-12, W-13.1, S-09), 3.1.0 code, worst-case fixture. Release rehearsed up to the publish step: no tag, no release, nothing on main.

**Result:** about 38 minutes from start to close. Handoffs between threads cost about 3 minutes in total; the design, copy and build gates took about 3 minutes together. QA's firmware run took 24 of the 38 minutes, because the simulator's touch path to the settings form had to be found; that path is now in the test, so the next run is one CI round (about 8 minutes). The only wait that remains is Gihad's approvals.

## Gate by gate

| Gate | Owner | Message arrived | Start | End | Work | Wait before start | Evidence |
|---|---|---|---|---|---|---|---|
| 0 Use cases + release scope | PM | 05:39:47 | 05:39:54 | 05:40:05 | 11 s | 7 s | drill-2/gate0-use-cases-and-scope.md |
| 1 Mockup | Design | about 05:40:15 | about 05:40:15 | before 05:42:31 | ≤ 2 min 16 s | ≈ 0 | drill-2/gate1-design/: diff 0.065%, anti-aliasing only; worst-case render added to the approved set |
| 2 Words + release notes | Copy | 05:42:31 | 05:42:36 | 05:43:06 | 30 s (notes and width checks pre-staged at 05:40) | 5 s | drill-2/gate2-copy/, copy/drill-2/release-notes-3.1.0-rehearsal.md |
| 3 Build + release ZIP | Build | 05:43:16 | 05:43:25 | 05:43:26 | 1 s | 9 s | drill-2/gate3-build/: Wingman-v3.1.0.zip, Suite rules OK, byte-identical to published 3.1.0 |
| 4 Automatic checks | QA | 05:43:26 | 05:46:09 | 05:50 | 4 min | **2 min 43 s** (QA thread busy) | CI green on integration branch; self-tests 12/12; 53/53 renders |
| 5 Firmware simulator | QA | | 05:50 | 06:14 | 24 min (5 CI rounds of about 8 min, finding the touch path) | | Ethos 26.2.1 X20RS + X20S screenshots in drill-2/gate4-6-qa/ |
| 6 QA sign-off | QA | | 06:14 | 06:15:34 | 1.5 min | | gate4-6-qa.md: numbers, traceability, "QA: pass (dry run)" |
| 7 Release (paper) | QA, PM | | 06:15 | 06:18 | 3 min | | PR template lines walked; steps 6.1-6.9 not run |
| PM close | PM | 06:16:04 | 06:16:10 | 06:18 | 2 min | 6 s | this file |

## Compared with drill 1

| | Drill 1 (counter idle, 784x294) | Drill 2 (Report home, 800x480 night) |
|---|---|---|
| How gates ran | Side by side, each role on its own | In sequence, real handoffs between threads |
| Total elapsed | about 6 min | about 38 min |
| Waits between threads | not measured | about 3 min total; 2 min 43 s of it at QA |
| Design + copy + build work | about 4 min | about 3 min |
| Firmware simulator | ran in CI, screenshots unreachable from the cloud | ran on 26.2.1, screenshots delivered as files, real settings form driven by touch; 24 min of iteration, next time about 8 min |
| Release | not rehearsed | ZIP built and checked, notes drafted and signed, release lines walked on paper |
| Tool snags | missing Python package; snapshot check crash | none; both drill-1 snags fixed |
| Open approvals | Gihad: mockup of a Keep screen (A5) | same (A5), plus a version rule for re-releases |

## What drill 2 taught

1. **Handoffs are cheap; one busy thread is the wait.** 2 min 43 s of the 3 minutes of waiting was QA, which was busy with other work. Fix: a role that gets a handoff while busy says so in one line with an estimated time, so the chain knows (all roles).
2. **Pre-staging works.** Copy prepared the release notes and width checks while design worked, so gate 2 took 30 s. Fix: when a drill or release starts, every role pre-stages from gate 0's scope (all roles; added to sop-gate0.md step 8).
3. **The firmware gate needs the worst-case fixture.** The simulator showed real rows only through a QA-only fixture, and the seeded data still lacks the red and yellow flags. Fix: a worst-case dataset in qa/datasets/gen.py built from gate 0's fixture (QA, on their list).
4. **Release SOP gap.** QA signs off on the integration branch, but a release is tagged on main. Fix: QA re-runs gate 4 on the merge commit and checks the rebuilt ZIP's hash against the signed one (build's RELEASE.md, from QA's note).
5. **Answered on firmware:** at 800x480 Ethos 26.2.1 shows full metric names ("Cylinder 1 max temp"), which closes design F6. Both forms are approved 3.1.0 behaviour.
6. **New 3.1.0 finding:** turning "Wingman assistant" on rebuilds the settings page, and it jumps back to the top just where the new sensor rows appear. Kept as today's behaviour; recorded as an edge case in W-17, in the evidence log, and as a candidate for the roadmap.

## Guardrails held
No app code changed (Wingman/ identical to tag v3.1.0), nothing pushed to main, no tag, no release, no raw-URL staging.
