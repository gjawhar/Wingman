# Wingman: project context for Claude Code

Wingman is a FrSky Ethos widget for gas planes. It speaks limits in flight, and its full page follows the flight by phase (Start, Flight, Report; 4.2.0 dropped 4.1's Warm-up). After each flight it shows a report judged against the plane's usual range, with a detail page per reading. It records plane setups and compares any two setups, and it has a mini flight counter built in. Widget key `flcnt20`, radio folder `scripts/Wingman/`, data in `scripts/FlightCountData/` (shared with Flight Count). Version 4.2.0 (on branch `claude/wingman-4.2.0`; 4.1.1 on `claude/wingman-4.1.1`; 4.1.0 on `claude/wingman-4.1.0`; 4.0.0 is PR 1), tags `wingman-v<version>`.

**Read [`BEST_PRACTICES.md`](BEST_PRACTICES.md) first.** It is kept byte-identical with the FlightCount repo, and it holds the rules every Ethos app here follows: file I/O, sources, events, instruction budgets (4f: wakeup 5k steady / 10k any, paint 10k, settings 8k), and resumable slices (4e). Several of these rules cost failed field tests, so don't "correct" them back to standard Lua idioms.

**The data contract is [`FLIGHTCOUNTDATA_SPEC.md`](FLIGHTCOUNTDATA_SPEC.md)** (spec 1.1, plane setups). It is byte-identical with the FlightCount repo and owned by the build role. A format change is a new spec version, made as two PRs (one per repo). Neither merges until both are green.

## Layout

- `apps/wingman/` and `shared/` are the source. `tools/build.py wingman` assembles `dist/Wingman/`, and the harness and simulator run against `dist/`. (Moving to the one-folder `src/` layout when the FlightCount tools land.)
- `Wingman/` is the 3.1.0 release, kept unchanged as the behaviour baseline. `qa/snapshots/wingman-3.1.0` holds its renders.
- `build/`, `template/`, `tools/` come from the family standards and are kept identical with the FlightCount repo.
- `qa/` is QA's kit: the contract test `qa/contract/run.py`, plus `qa/fixtures/FlightCount-4.0.0` (the released Flight Count, frozen).

## Checks (run before every push)

```
python3 tools/build.py wingman          # lint, compile, load check (create < 3k)
python3 harness/wm_smoke.py --dist      # behaviour + budgets (240 checks); without --dist: the 3.1.0 baseline
python3 harness/wm_run.py               # storage glitches, renames, clones, model switches
python3 harness/wm_replay.py            # real flight replays (add --ref for 3.1.0)
python3 qa/contract/run.py              # FlightCountData contract
python3 harness/wm_range_equiv.py       # usual ranges equal the keep-everything fold (memory trim)
python3 qa/budget/wm_4f.py               # 4f budgets on worst-case data (every instruction counted)
python3 harness/render.py --dist && python3 qa/render_extra.py --dist   # SVG renders in harness/out-dist
```

Use `lupa.lua54` (plain `lupa` is Lua 5.5). The harness file and source mocks are written in Lua, so instruction counts read about a third high compared with the radio. Its text widths also run about 25% wide compared with Ethos 26.2.1. QA's simulator shots are the check for fit.

## Things that are not obvious

- **Nothing heavy runs in create, configure, an event or paint.** The history load, the counter log, the sensor search, trace reads, setup reads and Compare's file reads all run as resumable jobs, a slice per wakeup. Paint draws only what wakeup prepared; the Compare screen fits its strings in wakeup.
- **Settings commit on leaving.** Ethos calls `write()` on every change while the form is open, and wakeup runs during settings. So sensor rows and setups are committed when settings close: the first paint clears `S.formOpen`, and the next wakeup commits. A flight close also commits a pending setup edit, which covers a widget that was off screen. On a model switch, a pending edit is written to the old model. **Known limit:** if you power off with a setup edit uncommitted and fly nothing after it, the edit is lost.
- **A sensor change restarts the metrics it feeds** (Gihad, 2026-12-21): RPM → run-up and full-throttle RPM, cylinder temps → their max and the spread, voltage → sag. 3.1.0 wrote the sensor key, which restarted nothing. Old rows stay as written.
- **Full-throttle RPM drops the first second of every in-air run** (Gihad, 2026-12-21). A one-time marker row makes that reading relearn once at upgrade. The RPM glitch filter and other RPM rule changes stay on hold.
- **Compare opens from settings.** The button marks the widget, and the screen shows when settings close. This was probed on an X20RS on 1.6.6: `system.exit` doesn't close settings, and a pop-up is too small. Each side is a setup, and its figure is the median of the setup's last 10 complete flights, whenever they were flown.
- **Wingman trims its history file** at 600 lines, back to 300 (spec section 7). Each flight takes two lines since spec 1.1 (the flight row plus its fsetup row).
- **Tightest budget: the first full-screen paint** (the Report at 800x480, layout measured) is 9.1k of paint's 10k under the harness. Anything added to that frame has to be paid for there. Boot and in-flight wakeups keep at least 1.4k headroom (qa/budget/wm_4f.py).
- **The usual-range fold keeps only what a range can read** (Gihad, 2026-12-22, memory): `harness/wm_range_equiv.py` proves it equals the keep-everything fold frozen in `harness/fixtures/`.
- **Erase keeps the setups file** (PM, W-20): a setup describes the plane's hardware, not its flights.
- **4.1 flight screen by phase** (Gihad, 2026-12-23, W-25 to W-30): `wm_phase.lua` holds the phase machine (`ph.tick`, once per wakeup), the Start/Warm-up/Flight screens and the strip. The live screen and its switch are gone, but the `wmLive` storage slot is still read and written in place; 4.1's keys are appended after every 4.0 key. The Report phase is the 4.0 Report drawn under the strip through `draw.originY`, its layout measured in wakeup; a frame that must measure skips the strip and asks for a repaint (4f). Big digits are capsules (rect + 2 filled circles) built in wakeup. `wm.phase()` and diag `phase` rows are for QA. The counter page's last-flight panel was removed for memory (unreachable since 4.0).
- **4.1.1 holds rarely used files only while in use** (Gihad, 2026-12-23, memory): `wm_settings`, `wm_compare` and `wm_detail` (split out of wm_screens) load on first use and are let go (`dropLazy` in wm_widget) once no widget has shown them for a second; settings wait until the pending setup edit is committed. `wm_detail` loads before the Detail is built (`wm.detail` returns nil without it). `wm_replay` loads only in the simulator. The Start/Warm-up/Flight screens stay loaded: swapping them would load files at takeoff and landing (the memory peak). `qa/budget/wm_4f.py` measures memory after a settings and Compare visit.
- **4.1.1 low idle and timer phases** (Gihad, 2026-12-23, W-25 change): with a "Low idle switch" set, low idle on (from off) moves Start or the Report to Warm-up, and only ignition off (Start) or the timer starting (Flight) leaves Warm-up; with none set, the RPM rule stays. The picked timer starting (`running()`, or its value moving where the radio lacks it) moves to Flight from Start, Warm-up or the Report. Only edges count: on or running at the first read does nothing. A Flight entered by the timer with no counted flight (`P.byTimer`, a bench run) writes nothing and goes back to Start on ignition off, a reset timer, or telemetry that was there lost 10 s; pausing keeps it; a counted flight takes over the usual rules. `wmLowIdle` is stored after every 4.1 key.
- **4.2.0 Temps on Start, no Warm-up** (Gihad, 2026-12-24): phases are Start, Flight, Report (strip of three). Start (design vals.js start3) shows the picture, the cylinder temps (full page: under the picture; standard: a 150 px column between the picture and narrower buttons), the plane voltage in bold Rounded digits inside the Plane power button and the RPM inside the Ignition button (laid out in wakeup, `buttonValue`), the radio battery on the name row, and "Engine running, N min N s" while it runs. Plane voltage levels as the 3.1.0 live screen: under 7.6 V a yellow "Low" pill, under 7.4 V a red "Very low" pill; on Flight the Plane tile goes yellow "Plane low" / red "Plane very low". Start leaves only on the timer starting or a takeoff; the fuel starts at zero when the engine starts on Start (the ground run counts). The "Low idle switch" row is gone; `wmLowIdle` is still read and written in place (positional storage). No tuning badge on Start (Gihad declined).
