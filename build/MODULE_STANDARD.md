# Module standard (build role)

Status: proposal, 2026-12-21. Every Lua file an app ships follows this. `tools/build.py`
and `tools/lua_lint.py` enforce the parts marked **[checked]**; review covers the rest.

## 1. Files and names

| Layer | Repo folder | Radio name prefix | Who may use it |
| --- | --- | --- | --- |
| Library (file I/O, data folder, csv, diag, clock, sources, loader, shell) | `shared/lib/` | `lib_` | every app |
| Counter (identity, log, counting, counter page, counter settings) | `shared/counter/` | `cnt_` | every app |
| UI (draw, chart, form helpers) | `shared/ui/` | `ui_` | every app |
| App files | `apps/<app>/` | the app's own (`fc_`, `wm_`, ...) | that app only |

Each repo holds one app, so "every app" above means this repo's app; the layers are a
way to keep files small and testable, not code shared with the other repo. Flight Count
keeps today's `shared/` and `apps/flightcount/` folders (renaming them is churn with no
pilot benefit); a new repo may use the same layout or `lib/ counter/ ui/` at the top.

- Radio folders are flat; every radio file name is unique across the app **[checked]**.
- `main.lua` and `app.lua` are written by the build, never listed **[checked]**.
- One job per module. Split when a file passes about 600 lines or holds two jobs a pilot
  would describe separately (today's `wm_host.lua`, 1,335 lines, becomes four).

## 2. Shape of a module

```lua
-- cnt_log.lua: the model's flight log (parse, slice load, write queue, undo/erase rows).
-- Reads and writes only through M.fileio. Pure parsing lives in local functions.
return function(M)
  local L = {}
  M.log = L                         -- the module's one public table, named in its header

  local S = { loaded = false }      -- all module state in one table (cheap to reset in tests)
  local fileio, csv = M.fileio, M.csv   -- dependencies, read once at load

  local function parseLine(line) ... end   -- private helpers are local, declared before use

  function L.load(key) ... end             -- public functions on the module table
  function L.reset() S = { loaded = false } end   -- every stateful module can be reset
end
```

Rules:

- The file returns **one function** taking `M` and adds **one table** to it. Nothing runs
  at load except definitions and reading dependencies from `M`.
- **No globals, no `require`** **[checked]**. Ethos names (`lcd`, `system`, `form`,
  `model`, `storage`, constants) are the only free names, and only in modules that are
  allowed to touch Ethos (below).
- Dependencies are read from `M` at load and must be listed **earlier** in `app.json`.
  A lazy module may use anything; nothing may depend on a lazy module except through
  `M.need("x.lua")`.
- Every `local function` is declared **above** its first use **[checked]** (a forward
  call is a nil global on the radio).
- State lives in one table `S` per module; `reset()` restores it (harness and model switch).
- Public functions are documented in one line above them when the name is not enough.

## 3. Who may touch Ethos

| Module kind | lcd | io | system / model / storage / form | Examples |
| --- | --- | --- | --- | --- |
| Pure logic | no | no | no | wm_flight, wm_history, counting rules |
| Storage | no | yes, only through lib_fileio | model, for identity | lib_fileio, cnt_log, cnt_identity, wm_store |
| Screens | yes, only through ui_draw | no | no (reads caches) | cnt_screen, wm_screens, wm_detail |
| Host and settings | through ui_draw | through lib_fileio | yes | lib_shell, cnt_settings, wm_host, wm_settings |

Pure modules take inputs as tables and act only through callbacks given to them
(`F.env.speak`, `F.env.appendTrace`), so the replay harness runs them on real logs.

## 4. Per-callback rules

| Callback | May | Must not |
| --- | --- | --- |
| power-up (main.lua body, init) | register the widget | load a module, open a file |
| create | resolve folder and config, start a slice load | read a whole log, enumerate sensors |
| wakeup | detection, one slice of any long job, build caches, invalidate | exceed its slice; build tables per tick |
| paint | draw cached strings and shapes | read files, format, measure uncached text, scan logs |
| event | change view state, invalidate | build caches (ask the next wakeup) |
| configure | build rows, each risky row under its own pcall | enumerate sources or sensors (ask wakeup) |
| read / write | adopt and save widget storage, apply closed-form actions | write a row per scroll step |

## 5. Data and files

- Read files only with `lib_fileio` (2 KB chunks, short read ends; unreadable = error).
- Append rows through the write queue; verify growth; one retry pass a second.
- CSV: append columns, never reorder; strip commas and newlines from free text.
- Every file and format in FlightCountData is in `FLIGHTCOUNTDATA_SPEC.md` (repo root);
  a change is a new spec version in both repos, with an upgrade test (BEST_PRACTICES 9e).

## 6. Errors and diag

- pcall at entry points and around anything a firmware may lack; keep the error text.
- `M.diag(code, detail)` for field trouble: short lower-case code, details without commas.
  The library adds time, model and (BEST_PRACTICES 12d) app name and version.

## 7. Tests that come with a module

- Pure logic: unit checks in the harness, including the edge cases from the use cases.
- Storage: injected glitches (failed open, short write, full card), rename, clone, model switch.
- Screens: render snapshot at every slot size and both themes; instruction count per view.
- Every new check has a self-test that plants its bug and goes red (BEST_PRACTICES 9d).
