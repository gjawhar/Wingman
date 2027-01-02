# Review: template/main.lua.in (first use of CODE_REVIEW.md)

Reviewer: build. Date: 2026-12-21. Change: the shared main.lua template and its loader
(branch claude/project-thread-267wo9, commit 232350f and the fixes below).
Result: **approved after 4 blockers fixed**; 1 nit left open, written below.

## Before review (SOP step 1)

- Use case: S-21 "Load safely on any radio" (product brief v2). Mockup: none (no screen).
- Words: one string, "[App] failed to load:", the same wording as 3.1.0's "Wingman failed
  to load:" with the app's name (S-26). Copywriting sign-off: pending.
- `python3 tools/build.py template`: OK. Self-tests: 26 pass.

## Checklist

N/A = the line does not apply to this file.

### Scope and behaviour
- [x] Only what S-21 asks for.
- [x] 3.1.0 behaviour kept: load on first create/read/configure, absolute folders first, retry every 5 s, failure text painted.
- [x] Nothing on hold touched.
- [x] Refactor golden files: N/A (new file; Wingman/ unchanged).

### Structure
- [x] Not a module (it is the entry point); no globals, no require (lint: 0 problems).
- [x] Locals declared above first use.
- [x] Pure logic: N/A. Shared only when shared: every app ships it.
- [x] Lazy modules supported: `M.need`, cached, tested.

### Callbacks and budgets
- [x] Power-up loads nothing and opens nothing (build load check).
- [x] create does no log read; it loads the core modules only.
- [ ] → [x] **Blocker 1 (fixed): create's cost was not measured.** The build now counts
      create's VM instructions and fails above 3,000 (template: 273). Self-test added.
- [x] Long work sliced: N/A here. Paint and event read caches only (they call the app).
- [x] Repaint gating: left to lib_shell (N/A here).

### Files and data
- [x] No file access except loading its own modules. N/A for the rest.

### Sources, events, time
- [x] `os.time()` for the retry window. Events passed through unchanged. N/A for sources.

### Errors and logging
- [x] Every callback pcall'd; failure painted as text.
- [ ] → [x] **Blocker 2 (fixed): faults were never logged.** They are now handed to the
      app's `M.diag` once per distinct message (BEST_PRACTICES 3).
- [ ] → [x] **Blocker 3 (fixed): a nil widget after "reload scripts" would crash every
      callback** (proposed 3b). All seven callbacks now return early on a nil widget; the
      build calls each with nil and fails if one throws. Self-test added.
- [x] An optional part failing leaves the rest running: a lazy module that fails sets
      the error line and returns false; the counter keeps going.

### Settings
- [x] configure only loads modules and calls the app. N/A for rows.

### Tests
- [x] Every check has a self-test that goes red (tools/tests/test_build.py, 26 checks).
- [x] lua_lint 0 problems; LuaLS 0 problems on dist/FamTemplate.
- [x] Render: N/A (the failure text is the only drawing).

### Release
- [x] Version comes from app.json into app.lua; tag check in `build.py --release`.

## Other findings

- **Blocker 4 (fixed): create's return value could be lost.** When the first load failed
  and wakeup later ran the app's create, a new table it returned was dropped. Now the
  rule is one table: Ethos's widget table is filled by the app's create and the return
  value is ignored, in both paths.
- **Nit (open): `persistent = true` and `title = false` are copied from Wingman for every
  app.** Fine for Flight Count and Plane health; a later app that needs the Ethos title
  strip would make them app.json options. No change until one does.

## What the checklist taught

The checklist found all four blockers through its error and budget lines. Added to the
SOP: the build now enforces two of them (create budget, nil widget), so the next review
does not depend on a person noticing.
