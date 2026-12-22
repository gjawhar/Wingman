# Code review SOP and checklist (build role)

Status: proposal, 2026-12-21. Build signs off code review on every PR and every change
under `shared/`. QA signs off separately (tests, simulator, acceptance criteria).

## SOP

1. **Before review starts** the PR must show, in its description:
   - the use case ids it implements (product management) and the approved mockup link (design);
   - the copywriting sign-off for any new or changed words;
   - `python3 tools/build.py <app>` OK for every app it touches (all apps if `shared/` changed);
   - harness, smoke and render runs green, with the budget table from the smoke output.
   Missing any of these: build replies "not ready for review" with the list and stops.
2. **Read the diff against the standard.** Go through the checklist below. Every finding
   is a PR comment with: the line, the rule (principle, module standard section or
   BEST_PRACTICES number), and the fix. Label each **blocker** or **nit**.
3. **Run it.** Build the app(s) and read the budget figures against `build/BUDGETS.md`;
   open the render snapshots for every slot size the change touches.
4. **Decide.** Approve when no blocker is open. A disagreement the author and build can't
   settle goes to Gihad with both views and build's recommendation, in plain language.
5. **After merge,** if the review found a new kind of bug, add a checklist line here and,
   if it is an Ethos lesson, a new BEST_PRACTICES rule (both repos, two PRs).

Turnaround: review the same session the PR is marked ready. Keep PRs small: one use case
or one refactor step per PR. A refactor PR changes no behaviour and says so.

## Checklist

### Scope and behaviour
- [ ] Only what the linked use cases and mockup ask for; no extra features, no imported ideas.
- [ ] 3.1.0 behaviour and approved wording unchanged unless a use case marked Change says otherwise.
- [ ] Nothing on hold touched (RPM glitch filter, RPM rule changes).
- [ ] Refactor PRs: golden files (harness output, renders) identical.

### Structure (principles 2, 7, 10; module standard 1-3)
- [ ] Each new file is one module of the standard shape, with the right prefix and folder.
- [ ] No globals, no `require`; dependencies read from `M` and listed earlier in app.json.
- [ ] Locals declared above first use.
- [ ] Pure logic stays pure; Ethos calls only in modules allowed to make them.
- [ ] Shared code only if a second app uses it; app code does not leak into `shared/`.
- [ ] Rare pages are lazy modules.

### Stored settings (BEST_PRACTICES 2)

- [ ] `storage.read` calls in exactly `write()`'s order, one statement each; a new setting added at the end of both.
- [ ] A stored or picked switch or sensor is type-checked (userdata) before it is indexed.
- [ ] A new file that touches storage, settings or saved data is listed in `DATA_PATHS` (`qa/sim/needs_sim.py`).

### Callbacks and budgets (principle 5; BEST_PRACTICES 4, 4b)
- [ ] main.lua loads nothing at power-up (build checks it).
- [ ] create does no log read or sensor enumeration.
- [ ] Long work is sliced in wakeup and resumable; detection keeps running during a load.
- [ ] Paint and event read caches only: no file read, no full-log scan, no string building per frame.
- [ ] Caches keyed on a data revision and the canvas size.
- [ ] Repaint at most once a second plus state changes.
- [ ] Budget figures from the smoke output are inside the limits at every slot size, on the worst-case data.

### Files and data (principle 3; BEST_PRACTICES 1)
- [ ] Reads through lib_fileio only (chunked, short read ends, unreadable is an error).
- [ ] Appends verified and queued; no rewrite except models.csv (re-read, temp-and-rename).
- [ ] CSV columns appended, never reordered; free text cleaned of commas and newlines.
- [ ] Any FlightCountData change is a new version of `FLIGHTCOUNTDATA_SPEC.md`, with an upgrade path, an upgrade test and the matching PR in the other repo.
- [ ] `qa/contract/` passes, including the cross-app checks against the other app's pinned release.
- [ ] Nothing writes into an install folder or deletes from the data folder.
- [ ] Works when both apps are on one model (no double count, no lost model record).

### Sources, events, time (BEST_PRACTICES 2, 5, 6)
- [ ] Sources persisted by name; nil sources re-resolved in wakeup.
- [ ] Logic switches tested `> 0`; `age()` -1 treated as no data.
- [ ] Touch acts on TOUCH_END only; every action reachable by wheel + Enter, tap and key.
- [ ] `os.time()` for real time; `os.clock()` only for sub-second measurement, never for dates.

### Errors and logging (principle 6; BEST_PRACTICES 3, 9)
- [ ] Every entry point pcall'd; faults shown as text and logged to diag once per distinct message.
- [ ] Native calls expected to work log their error text at least once.
- [ ] Optional parts fail without taking the counter down.

### Settings (BEST_PRACTICES 8)
- [ ] No source enumeration while building the form; risky rows under their own pcall.
- [ ] Destructive actions applied on close; last rows focusable; edits take effect at once.

### Tests (BEST_PRACTICES 9, 9b-9e)
- [ ] New behaviour has harness checks, edge cases included, using radio-like mocks.
- [ ] New checks have a self-test that goes red on the planted bug.
- [ ] lua_lint and LuaLS: no errors; LuaLS warnings not above the baseline in BUDGETS.md.
- [ ] Render snapshots updated and looked at for layout changes.

### Release (BEST_PRACTICES 10, 10b)
- [ ] app.json version, release notes heading and tag agree (build `--release` checks).
- [ ] CLAUDE.md and FEEDBACK.md updated with what changed and what is unverified on hardware.
