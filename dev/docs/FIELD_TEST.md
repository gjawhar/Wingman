# Wingman 3.0.0: first field test

Written 2026-11-16 night, for the morning. Everything below is in plain steps.

## Where things are

| What | Where |
| --- | --- |
| The widget, 9 files, ready to copy | `~/Downloads/Wingman-3.0.0-install/Wingman/` (identical to `Wingman/` in the repo) |
| Optional history seed for the Skywing | `~/Downloads/Wingman-3.0.0-install/optional-seed-for-SKYWING/M1_wm.csv` |
| The simulator, already set up | FrSky Suite, X20RS, Ethos 1.6.8. Wingman is installed there with 93 flights of history and a replay of a real flight |

Nothing is committed in git yet. The rename to the `Wingman` folder, the new modules, the harnesses,
the design and the mockups are all in the working tree.

## 1. Look at it in the simulator first (10 minutes)

1. Open FrSky Suite, pick the X20RS on 1.6.8.
2. The home screen that used to hold "WM Probe" now shows Wingman: in the simulator copy only, Wingman
   also answers to the probe's slot, so nothing needs adding. The counter shows Lifetime 156 (seeded)
   and the result mark for the last seeded flight.
3. Open the widget's settings, scroll to the Wingman section, switch **Wingman assistant On**, leave the
   form. The simulator copy has a `replay.csv` beside `main.lua`: with the assistant on, Wingman reads
   that file as if it were live telemetry. The flight is the real one from 10 November, 18:14, about
   two minutes long.
4. Watch: the status line, the live values in the settings rows, then the pop-up when the replayed
   kill switch goes. It should say full-throttle RPM up, with Keep watching / New normal / Show details.
5. Try Show details, the wheel, Enter, Return, taps. Set a Live screen switch in settings and flip it
   to see the Live view. The simulator cannot speak or vibrate.
6. If something is wrong, do not fix it in the simulator folder; tell me and I fix the repo.

To replay again: quit FrSky Suite completely (Cmd+Q), then I reset the data folder and you relaunch.

## 2. Install on the X20RS (5 minutes)

1. Plug the radio in as a USB drive. Copy the folder `Wingman` into the radio's `scripts/`, so the path
   is `scripts/Wingman/main.lua`.
2. **Delete `scripts/FlightCount2`** from the radio. Both register the same widget. Your data in
   `scripts/FlightCountData` stays exactly where it is and is picked up unchanged: your 157 Skywing
   flights, settings and logs.
3. Optional, recommended for a useful first day: copy `optional-seed-for-SKYWING/M1_wm.csv` into
   `scripts/FlightCountData/`. It is the 93 Skywing flights from the SD-card logs, run through
   Wingman's own rules, so tomorrow's flight is compared with real history instead of starting a
   5-flight learning period. `M1` is the Skywing's key on your radio (checked in `models.csv`). Without
   it, the first five flights say "Learning".
4. Eject, restart the radio. The widget is now called Wingman; it is on your screens where Flight
   Counter 2 was. The status line will say "Delete the old FlightCount2 folder" if step 2 was missed.

## 3. Settings on the Skywing (3 minutes)

In the widget's settings, below the counter's rows:

- Wingman assistant: **On**.
- Ignition switch (ends the flight): pick **SF in its kill position** (the position that stops the
  engine). This is the flight-end signal. Without it, nothing is compared.
- Live screen switch: any spare switch position, for the pre-flight screen. Optional.
- Temperature limit 375 °F and voltage limit 7.2 V are the defaults. Change if you want.
- Sensors: the rows should already show ENGINE RPM, LEFT TEMP, RIGHT TEMP, RxBatt, VFR 2.4G, VFR 900M,
  RSSI 2.4G, RSSI 900M, each with its current value once the plane is on. Press Find sensors if a row
  says Not set.

## 4. At the field, what to expect

- **Before the flight**, with the plane on: flip the live switch and check the four tiles read sensibly.
  If a tile shows a dash, that sensor is not sending.
- **Run-up**: hold full throttle for 3 seconds or more before takeoff if you want the run-up RPM row to
  have a value this time. A one-second blip gives "Not compared", which is fine.
- **In flight**: the limits speak only if a cylinder passes 375 °F for 3 s or the pack drops under 7.2 V
  for 3 s. Silence is normal.
- **After the kill switch**: once the sticks are still for 2 seconds, the pop-up appears if anything is
  a new high or low. With the seed, full-throttle RPM is likely to flag "Up" again if the 24x9 prop is
  still on, because the last two flights with it were flagged and not adopted. That is the rule
  working: press **New normal** if the prop is staying.
- **Keep watching** leaves things as they are; **Show details** opens the report.
- Switching the radio off before the pop-up shows counts as Keep watching; the home mark keeps the result.

## 5. What to bring back

Plug the radio in afterwards and I read these myself:

- `scripts/FlightCountData/diag.csv` (Wingman writes `wm_*` rows there: flights closed, dialog failures, write failures)
- `scripts/FlightCountData/M1_wm.csv` and `M1_t1.csv` to `M1_t5.csv`
- The day's `logs/SKYWING-88-*.csv`, so the replay harness can be run on the same flight

And from you: whether the pop-up came when you expected, whether speech happened or not, and anything
that looked wrong on the screens.

## 6. If it misbehaves

- A red "Wingman error ..." line at the bottom of the widget: the counter keeps counting; note the text.
- To go back to Flight Counter 2: delete `scripts/Wingman`, put `scripts/FlightCount2` back from the
  release ZIP. The data folder is untouched by Wingman apart from the new `M1_wm.csv` and `M1_t*.csv`
  files, which can simply be deleted.
