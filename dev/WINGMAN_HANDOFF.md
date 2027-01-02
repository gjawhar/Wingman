# Wingman handoff

Written 2026-11-15 for Claude Code, to continue work started in a Claude chat session.

## Where things stand

Flight Counter 2 (v2.0.1, `FlightCount2/`) is being extended into **Wingman**, a flight assistant for FrSky Ethos (X20RS). Requirements are agreed and were checked against 94 real telemetry logs. A probe widget is written but **has not yet been run on the radio**. Nothing in `FlightCount2/` has been changed.

**Next steps, in order**

1. Gihad runs `probe/WMProbe` on the X20RS (steps below) and brings back `scripts/WMProbe/log.txt` and `trace.csv`, plus what he saw and heard.
2. Read the log against the 13 probe questions and record the answers. Adjust the requirements where an answer is "no" (fallbacks are listed with each question).
3. Only then design the build and write code.

Do not start building Wingman before the probe results are in. Questions 1, 2, 3 and 5 decide the architecture.

## How Gihad works

- Edge cases are resolved up front, not during the build.
- Everything designed must be possible in Ethos: built-in fonts only, no text drawn as images. Rounded corners are fine.
- Verify what Ethos allows with a probe on the radio before relying on it. Past designs used fonts Ethos does not have.
- No user input during normal use. The app reports a change and never judges it good or bad.
- Write for him in plain language; he is not reading the Lua.

## What is in this repo

| Path | What it is |
| --- | --- |
| `FLIGHT_COUNTER_SUMMARY.md` | Factual description of Flight Counter 2.0.1: entry points, counting rule, layouts, fonts, palette, storage, proven API calls |
| `FlightCount2/` | The shipping widget (`main`, `core`, `draw`, `screen`, `config`) |
| `probe/FCProbe`, `probe/FCFonts` | Earlier probes; the pattern WMProbe follows |
| `probe/WMProbe/main.lua` | The Wingman probe. Dry-run only against a mocked Ethos, never on a radio or the simulator |
| `analysis/` | Python scripts used to replay the Skywing logs, plus `flights3.json` (per-flight metrics). Scratch quality; paths inside point at a mount that will not exist on your side |
| `harness/`, `mockup/`, `tools/make_zip.py`, `docs/screenshots/` | Existing test harness, mock-ups, packaging |

Outside the repo:

- Telemetry logs: the radio's SD card, `/Volumes/SD CARD/logs/` when plugged in. 94 files named `SKYWING-88-*.csv` (Skywing Laser 88", twin cylinder).
- The visual requirements document with wireframes is a Claude Doc, "Wingman requirements v2": https://claude.ai/artifact/KLTwXX7xFzyGBTkTjLXcWW. You cannot read it; everything decided in it is repeated below. If you need the wireframes, ask Gihad to export it.
- Ethos Lua API reference: https://github.com/FrSkyRC/ethos-lua-doc (the official frsky-rc.com LuaDoc blocks automated fetching).

## Product definition

Wingman is the flight counter with an assistant added. It has three jobs:

| Job | When | Compared against | How the pilot finds out |
| --- | --- | --- | --- |
| Count | Every flight | Nothing | Silent, on the home screen as today |
| Limits | Engine running or in flight | Fixed thresholds | The current value is spoken and repeated |
| Changes | After ignition kill | The plane's last 10 flights | Pop-up with vibration and tone |

Fixed constraints:

- Keep widget key `flcnt20` and data folder `FlightCountData`, so settings and logs carry over. Only the displayed name changes to Wingman.
- One switch turns all Wingman features off, leaving the counter. Features are on by default.
- Follow the Ethos system theme. No day/night setting.
- Optimized for the X20 and its variants.
- Out of scope: jets, any report off the radio, custom spoken phrases (speak the value only), settings shared across models, VFR or RSSI limit alerts (Ethos has them), engines with more than 2 cylinders, tracking low RPM.

## Flight boundaries

- **Start:** when the counter counts the flight (trigger switch, a logic switch, on for the delay). One count per power cycle stays the default; a second flight without a power cycle is not counted, so not tracked.
- **End:** ignition kill. The counter has no flight end today, so this is new. Gihad's ignition kill is switch SF.
- **No ignition switch set:** change tracking and the pop-up stay off and the home status line says to set one. Limits and the live screen still work.
- **Plane powered off before the ignition switch moves:** 10 seconds without telemetry ends the flight, evaluated on the data already collected.
- **Radio off, model changed, or crash mid-flight:** samples are written as they arrive; the flight is closed at next start-up, marked incomplete, and left out of the history.
- **Engine running** is the first available of: RPM above 1,000 for 2 seconds; ignition switch on; flight in progress.
- **Engine stopped:** RPM reads zero for 3 seconds. Brief zero readings up to 1.6 seconds are common in the logs. After a stop, temperature and RPM sampling stop and zero is never recorded as a new low.
- **Ground run before the flight** is attached to that flight.

## Change detection

A value is flagged only when it is a **new high or new low beyond the whole range of the last 10 flights**, by at least the step below. The average is not used.

| Metric | Yellow at least | Red at least |
| --- | --- | --- |
| Cylinder max temp (each cylinder) | 15°F | 25°F |
| Cylinder spread (hottest minus coolest) | 10°F | 20°F |
| Ground run-up RPM | 125 | 250 |
| Full-throttle RPM in the air | 125 | 250 |
| Voltage sag | 0.05 V | 0.10 V |
| VFR low (per band) | 10 points | 20 points |
| RSSI low (per band) | 6 dB | 10 dB |

Status colors: green = within usual range; yellow = smaller change, or a tracked sensor sent no data all flight ("No data"); red = significant change either way, or an in-flight limit was reached; gray = not tracked or still learning. Yellow and red trigger the pop-up. Colors always sit beside a word.

Rules:

- **Learning:** the first 5 flights of a plane are recorded, shown gray ("Learning 3 of 5"), never flagged.
- **Dismiss** applies to this flight only; the range is left alone, so a lasting change flags again. Doing nothing counts as Dismiss.
- **Dismiss permanently** adopts every listed change as the new usual value at once.
- A flagged value stays out of the range until dismissed permanently, or until the same change has been flagged 3 flights in a row, when it joins on its own.
- No sensitivity setting. No separate history per flying style; IMAC practice will flag and that is accepted.
- Flights are ordered by position in the log, not by date (the radio clock has been wrong; 16 logs are dated 2016).
- Changing a metric's sensor restarts that metric's history. A copied model starts empty. A renamed model keeps its history, as the counter does.

Metric definitions:

- **Full-throttle RPM in the air:** typical RPM across every moment the throttle stick is at full. Needs 10 seconds at full throttle in total across the flight, else gray. This replaced peak RPM: a prop change from 24x10 to 24x9 moved it about 290 RPM while peak moved 44.
- **Ground run-up RPM:** only from a deliberate run-up, full throttle held 3 seconds or more before the flight is counted. Typical RPM during the hold, skipping the first second. Compared with the last 10 run-ups, not the last 10 flights. A normal one-second check gives gray. Untested on real data because the logs start in the air.
- **Voltage sag:** the single lowest reading in the flight against the voltage in the 20 seconds around it. No hold time.
- **Link:** VFR and RSSI tracked separately for each band the receiver reports (2.4G and 900M). Dropouts are counted for the link metric.
- **Cylinders:** 1 or 2. With one, the second cylinder row and the spread row are not shown.

## In-flight limits

| Limit | Default | Fires when | Spoken |
| --- | --- | --- | --- |
| High temperature | 375°F on any cylinder (190°C if the sensor reports Celsius) | Above for 3 seconds, engine running | Hottest cylinder's value |
| Low voltage | 7.2 V (2S LiPo assumed) | Below for 3 seconds continuously | Current value |

- Repeats every 5 seconds while the condition lasts. If both are active the two values alternate; the spoken unit tells them apart.
- Both limits are user-changeable. No special handling for other battery types.
- The voltage limit arms from the receiver voltage sensor automatically; the temperature limit arms once a cylinder sensor is found or picked.
- A limit reached is logged on the flight and shows red in the pop-up.

## Sampling and data handling

- Sample every 2 seconds; voltage and VFR keep the worst value in each window.
- Keep all flight summaries; keep the trace for the last 5 flights (for the detail view).
- Ignore samples during a telemetry dropout and for 2 seconds after.
- Ignore voltage below 3.7 V and temperatures outside a plausible range, for both limits and changes.
- SD write failure: same as the counter. Keep running, retry every second, say so on the status line.
- Two Wingman widgets on one model share one state.

## Screens

Full-page widget is 784 x 294 px on the X20RS. Fonts: 15, 18, 25, 27, 37, 49 px tall; bold exists for the four smaller sizes, the two largest use the counter's drawn-twice bold. Every screen must work with the scroll wheel, Enter and the return key as well as touch.

- **Home:** the existing counter screen, unchanged, plus a small result mark beside the last-flight time: "All clear" in green, or "N changes" in yellow or red.
- **Flight report:** fixed-order rows that never reorder, 10 rows at most (2 cylinders, spread, 2 RPM, sag, 4 link). Switched-off metrics are not shown.
- **Live (pre-flight):** shown while a switch chosen in settings is on; returns to the previous screen when it goes off. Largest digits. The usual full-throttle RPM sits beside live RPM. Voltage number is green at 7.6 V or higher, yellow from 7.4 V, red below. Tiles are labelled "Alarm limit".
- **Post-flight pop-up:** standard Ethos dialog with Dismiss, Dismiss permanently, Details. Vibration and tone, nothing spoken. Waits until the sticks have been still for 2 seconds after the flight ends. One pop-up lists all changes.
- **Metric detail:** one metric at a time. Flight timeline with the usual-range band, a 12-flight trend, "Change 1 of 3" and a Next change button, Back. For flights older than the last 5, trend only.
- **Settings:** a Wingman section below the counter's settings in the Ethos form. Sensors pre-filled from default Ethos names, each with its current value in parentheses. A Find sensors button repeats the pre-fill. A metric with no sensor shows Not set and stays off.
- Smaller widget slots keep the counter's layouts plus a status mark; the other screens need the full page.

## What the log replay found (Skywing, 93 flights, 88 after learning)

- Limits never fired: max temp 338°F, min in-flight voltage 7.45 V.
- A rule measured from the middle of the range would pop up on 45 to 71% of flights. The new-high/low rule: about 13% (roughly 15 of 88 with the final metric set).
- Right cylinder runs about 62°F hotter than left, which is why spread is learned, not a target.
- Value-change intervals: RPM about 0.55 s, VFR 0.56 s, RSSI 0.33 s, voltage as fast as 0.27 s, temps about 3.2 s. Log rows every 0.27 s.
- Sag: typical 0.09 V, largest 0.16 V.
- 90 of 93 flights reach 10 seconds of full throttle in total.
- Log columns: `RxBatt(V)`, `VFR 2.4G(%)`, `VFR 900M(%)` (headers are duplicated; the last occurrence has the data), `RSSI 2.4G(dB)`, `RSSI 900M(dB)`, `LEFT TEMP(°F)`, `RIGHT TEMP(°F)`, `ENGINE RPM(r/m)`, `Throttle`, switches SA to SJ, LS1 to LS12. SF is ignition kill; SB is rates (other position means IMAC practice).

## The probe

`probe/WMProbe/main.lua` registers a widget (`wmprobe`, "WM Probe") and a background task (`wmprobt`, "WM Probe task"). It writes `SCRIPTS:/WMProbe/log.txt` and `trace.csv`. Every call is pcall-wrapped. It has eight on-screen buttons, reachable by touch or scroll wheel plus Enter: Speak, Tone + buzz, Dialog now, Dialog 15 s, Task dlg 15 s, Page 15 s, Line test, Sensors.

**Install**

1. Copy `probe/WMProbe` to the radio's `scripts` folder and restart the radio.
2. On the Skywing model, add the WM Probe widget to a full-page screen.
3. Under Model > Lua, enable WM Probe task.
4. In the widget's settings, pick the ignition switch (SF) and a sensor in each sensor field. Check that the "Live value" line updates while the form is open.

**Run (plane powered for telemetry, engine off)**

1. Leave the probe on screen for 30 seconds.
2. Turn the scroll wheel, press Enter, press return, tap a button or two.
3. Speak: three numbers with units should play one after another.
4. Tone + buzz.
5. Dialog now, and press one of its three buttons.
6. Dialog 15 s, then switch to another home screen and wait. Does a dialog appear?
7. Task dlg 15 s, then open the Model menu and wait. Same question.
8. Page 15 s, then go to another screen and wait. Does the radio jump to home screen 1?
9. Line test.
10. Flip the ignition switch a few times and wiggle the sticks.
11. Leave the radio on a different screen for 30 seconds.
12. Power the radio off with the plane still on, then back on.

The log only knows a call did not error. Whether a dialog really appeared (steps 6 to 8) and whether speech queued (step 3) must come from Gihad.

**Questions and where the answer shows up**

| # | Question | Evidence in the log | If no |
| --- | --- | --- | --- |
| 1 | Does it keep running off screen, and how often? | `tick` lines: `wWake` (widget) and `tWake` (task) per 10 s while `vis=false` | Blocking. Use the task for limits and logging; if neither runs, limits only work on screen |
| 2 | Can one widget take touch, wheel and keys? | `wevt` lines and `button ... via touch / enter key` | Blocking. Each screen becomes its own widget page |
| 3 | Per sensor: value, unit, current or lost | `sensor name=... val= unit= age= state=` lines; `tel=` in ticks | Blocking |
| 4 | Speak a number with its unit, queued | `playNumber` lines plus what was heard | Tone pattern instead |
| 5 | Dialog over another screen or menu, three buttons | `openDialog[widget wakeup]`, `openDialog[task]`, `dialog[...] pressed`, plus what was seen | Vibration and tone only; result waits on the home mark |
| 6 | Vibration and tone | `playTone`, `playHaptic` | Pop-up is visual only |
| 7 | Switch brings a screen to the front and back | `openPage home=0` plus what was seen; `ignition switch ... state=` | Pilot pages to the live screen by hand |
| 8 | Read stick movement and throttle position | `analogs` line; `stick=` in ticks | Fixed delay for the pop-up |
| 9 | Sensor picker with live value; list sensors; default names | `configure form built`, `live value in settings form`, `sensors listed by getSources`, `read:`/`write:` lines | Pre-fill only voltage, VFR, RSSI |
| 10 | Clock finer than one second | `clock ... minStep=` | Hold times accurate to about a second |
| 11 | Sensor update rates | `rate per 10s (changes/maxAge)` | Sets sampling and hold times |
| 12 | Memory and 360-segment line speed | `luaFree=` in ticks; `line test: 360 segments in ... ms` | Thin the timeline |
| 13 | Appending every 2 s is smooth and survives a power cut | `append n= avg= max= fail=` in ticks; `trace check` on the next boot | Summaries only, no timeline |

Also dumped at boot: Ethos version and board, and the names in `system`, `form`, `model`, `lcd`, and the `EVT_`, `KEY_`, `TOUCH_`, `CATEGORY_` constants. Use those to confirm an API exists on his firmware before designing around it.

**API facts taken from the docs, not yet confirmed on his radio**

- `system.registerTask` gives a background task (enabled per model under Model > Lua). This is the likely home for limits and logging if a widget stops waking when off screen.
- `system.getSources(category)` and `system.openPage` are marked "since 26.1.0"; `system.toast` "since 26.2.0". His firmware version is unknown until the probe log says.
- `system.openPage` can open a home page by index, a system or model page. Nothing in the docs opens a specific widget or returns to "the previous screen", so the live-screen switch (question 7) may need the fallback.
- `Source:age()` gives milliseconds since the last telemetry update; `CATEGORY_SYSTEM_EVENT` / `TELEMETRY_ACTIVE` gives link state.
- Relative file paths only resolve while a script loads; use `SCRIPTS:/...` in callbacks.
- Home-screen widgets get key events only when they have focus (`lcd.hasFocus()`).

## Known loose ends

- The requirements doc's flight report and settings wireframes still show single VFR and RSSI rows; the decision is one row per band.
- Default Ethos sensor names for RPM and temperature are unknown until the probe lists them. Gihad's are named `ENGINE RPM`, `LEFT TEMP`, `RIGHT TEMP`.
- The ground run-up rule has never been tested on real data.
