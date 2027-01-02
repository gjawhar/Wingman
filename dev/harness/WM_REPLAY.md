# Wingman replay harness: results

`python3 harness/wm_replay.py` runs ten synthetic scenarios against `FlightCount2/wm_flight.lua` and
`FlightCount2/wm_history.lua` through a fake Ethos. `python3 harness/wm_replay.py harness/logs/skywing`
also replays every Skywing log as one power cycle each, with one history carried across all of them,
and compares the tracker's metrics with `analysis/flights3.json`. The logs live in `harness/logs/`,
copied from the radio's SD card (`/Volumes/SD CARD/logs/SKYWING-88-*.csv`) and kept out of git.
Full output of the last run: `harness/out/wm_replay.txt` (also out of git).

## Run of 2026-11-16 (94 logs, probe-confirmed Ethos 1.6.6 behaviour assumed)

| What | Result |
| --- | --- |
| Synthetic scenarios | 10 of 10 pass |
| Flights replayed | 94; 93 complete, 1 abandoned as incomplete (the log has no ignition kill) |
| Flights ended by the kill switch | 93 |
| Cylinder maxima, VFR low, RSSI low | identical to the analysis on every flight |
| Full-throttle RPM | 90 flights compared; median difference 5 RPM; 3 flights differ by more than 50, the worst by 168 on a flight with only 16 s at full throttle |
| Voltage sag | about 0.05 V lower than the analysis on most flights, by definition: Wingman compares the low with the 20 s around it, the analysis used the whole flight's median. Wingman's sag: median 0.06 V, largest 0.15 V |
| Ground run-up | never available, as expected: the logs start in the air |
| Pop-ups | 16 of the 88 flights after learning (18 %). The handoff estimated about 15 |
| No data | none; every sensor sent data on every flight |

The pop-ups, in log order, with what they flagged:

| Flight | Flags |
| --- | --- |
| 2016-07-06 13:34 | Full-throttle RPM down 170 |
| 2016-07-12 11:50 | Cylinder 1 up 29, cylinder 2 up 20 |
| 2026-07-20 14:09 | Spread up 41 |
| 2026-07-20 14:40 | Spread up 43 |
| 2026-07-23 14:18 | Spread up 37 |
| 2026-07-23 15:15 | Spread up 13 |
| 2026-07-23 16:04 | Spread up 11 |
| 2026-08-03 16:26 | VFR 900M down 24, full-throttle RPM down 140 |
| 2026-08-06 14:27 | Five changes: cylinder 1 down 37, cylinder 2 down 18, spread up 15, VFR 2.4G down 11, full-throttle RPM down 130 |
| 2026-08-06 14:48 | Spread up 27, cylinder 1 down 36, VFR 900M down 10 |
| 2026-08-06 15:45 | Spread up 24, cylinder 1 down 30 |
| 2026-08-27 13:15 | Full-throttle RPM down 130 |
| 2026-08-27 13:34 | Spread up 19 |
| 2026-09-11 17:01 | Cylinder 2 down 18 |
| 2026-10-23 14:59 | VFR 900M down 17 |
| 2026-11-10 17:42 | Full-throttle RPM up 320 (the 24x9 prop) |

Reading it: the July 2026 run of spread flags is the left cylinder dropping from about 260° to about
210° while the right stayed put, which the spread row catches before the cylinder rows do; the
August 6 flight with five changes was a short, cool, low-link flight; the last pop-up is the prop
change the handoff describes, which the full-throttle rule was chosen to catch.

## What the harness does not cover

Speech and vibration, the dialog, the screens, the settings form, file writes on the card, and the
instruction budget per paint. Those are the simulator's and the radio's job (design section 19).

## Harness set (2026-11-16 night)

| Command | What it proves | Last result |
| --- | --- | --- |
| `python3 harness/run.py` | The counter's own core, unchanged behaviour | 69 checks pass |
| `python3 harness/wm_replay.py` | Tracker and history logic on synthetic flights | 10 scenarios pass |
| `python3 harness/wm_replay.py harness/logs/skywing` | The same against 94 real Skywing logs; writes `harness/out/wm_seed.csv` and `replay.csv` for the simulator | 93 complete, 16 pop-ups |
| `python3 harness/wm_smoke.py` | The whole widget (main.lua and all modules) under a fake Ethos: boot, settings, a flight, every screen by key and touch, the pop-up, New normal, limits, erase | 47 checks pass |
