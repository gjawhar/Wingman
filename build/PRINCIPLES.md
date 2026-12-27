# Architecture principles (build role)

Status: proposal, 2026-12-21; revised the same day for the two-repo strategy Gihad
approved (each app has its own repo and all of its own code; the only link is the
FlightCountData spec). Applies to Flight Count (this repo) and Wingman (its own repo,
which carries a copy of these documents). Owner: build. Change by PR with build's
review; disagreements go to Gihad with a recommendation.

These sit on top of `BEST_PRACTICES.md` at the repo root (the Ethos rulebook, identical
in both repos, with the additions Gihad approved on 2026-12-21).

## The ten principles

1. **Behaviour is the spec.** 3.1.0's behaviour, screens and approved wording are kept
   exactly unless product management proposes a change and Gihad approves it. A refactor
   proves itself against golden files (harness output, instruction counts, renders), not
   by reading well.

2. **One repo per app, and the repo owns all of it.** Each app ships alone, as its own
   folder and ZIP, from its own repo, with no code taken from the other at build or run
   time. A fix both apps need is made in each repo and tested in each. A pilot who
   installs Flight Count carries no health code.

3. **The data folder is the contract.** `scripts/FlightCountData/` belongs to no app and
   is described by one document, `FLIGHTCOUNTDATA_SPEC.md` (spec 1.0), byte-identical
   at the root of both repos. Logs are append-only; the only rewritten file (models.csv)
   is re-read just before it is rewritten. The same compatibility kit (`qa/contract/`)
   runs in both repos on every push, against the other app's released code. Any format
   change is a new spec version with an upgrade path, landed in both repos.

4. **Nothing at power-up.** main.lua registers the widget and loads nothing; modules load
   on the first create, read or configure. Rare pages load on first open and cost no RAM
   until then.

5. **Every callback inside its budget, at worst case.** create, wakeup, paint, event and
   the settings page each have a hard instruction limit (`build/BUDGETS.md`), measured on
   a full season of data at every slot size, both themes, for every app, on every push.
   Long jobs run in resumable wakeup slices; paint and event only read caches.

6. **A fault is visible, local and logged.** Every entry point is pcall'd. A fault shows
   as text on screen and a diag.csv row naming the app. A fault in an optional part
   (the health assistant, a lazy page) leaves the counter running.

7. **Modules are private and explicit.** Each module is one file that returns one
   function taking the app's table `M`. No globals, no `require`, no hidden order: a
   module reaches another only through `M`. Two apps in one Lua state never share code
   at run time.

8. **Pure logic apart from Ethos.** Logic that can be pure (the flight tracker, history
   and judgement, counting rules, layout maths) never touches `lcd`, `io`, `system` or
   `model` directly. It gets its inputs as tables and its outputs go through callbacks,
   so the harness and the replay tools run it on real logs.

9. **Built, not hand-made.** Radio folders are assembled by `tools/build.py` from
   `app.json`; nobody edits `dist/`. The harness, the simulator and the release ZIP all
   use the built folder, so what is tested is what ships.

10. **Standards are copied, code is not.** These build documents, the template, the
    tools and the QA kit are copied into each repo and kept identical by a version line
    and hashes; a standards change lands in both repos as two PRs. App code is never
    copied across: each repo may grow its own counter, library and screens, and only
    the spec says how they must agree.

## How they show up in a review

Each principle has checklist lines in `build/CODE_REVIEW.md`. A PR that breaks one is
blocked at build's gate unless Gihad approves the exception, and the reason is written
in the PR and in CLAUDE.md.

## What the principles deliberately do not do

- No framework or class system: plain tables and functions, the way the radio runs fastest.
- No speculative abstraction for future apps (electric, jet): a new app gets a new repo
  from the template and the copied standards.
- No code generation beyond stamping main.lua and writing app.lua.
