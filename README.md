# Wingman

Wingman: your gas plane's health. A FrSky Ethos widget that watches your engine and your link on every flight, tells you when something changes, and counts your flights.

**Plane health is always on.** Wingman speaks up when a cylinder runs hot or the receiver voltage drops. Before a flight it gives you a live screen. After each flight it compares every reading with the plane's last 10 flights. The last flight's report is the home screen.

**The counter is built in.** Today and Lifetime sit on the report, with the counter's status underneath. Flights are counted from a switch you choose, exactly as in Flight Counter 2. For the month, the year and the 12-month chart, put [Flight Count](https://github.com/gjawhar/FlightCount) on the model instead. Use one app per model. Both apps keep their data in the same folder, so a model's flight counts carry over if you move it between them. Flight Count doesn't use setups.

**Plane setups and Compare planes.** Record each plane's engine, propeller and a setup note. Then compare any two setups: two planes, or one plane on its old and new prop.

Wingman 4 replaces Wingman 3 in place, using the same widget and the same folders, so your counts, history and settings carry over. The "Wingman assistant" switch is gone, so plane health is on for every model after the update. Wingman fills in sensors by name on its own, so spoken limits can start as soon as a cylinder temperature or receiver voltage sensor is found or picked.

<!-- copy: fill at release: radio + Ethos versions actually tested. QA so far: FrSky Suite X20RS simulator, Ethos 26.2.1; Gihad's X20RS runs 1.6.6. -->
Tested on {radio} running Ethos {versions}, and in the FrSky Suite X20RS and X20S simulators on Ethos 26.2.1.

## Screenshots

<!-- build: capture from the simulator into docs/screenshots/. Alt text reads out what is on screen. -->
| Report (full screen) | Live screen |
|---|---|
| ![Flight report: result, landing time, every reading with this flight, usual range and status, and the Today / Lifetime tile](docs/screenshots/report-full.png) | ![Live screen: Cylinder 1, Cylinder 2, RPM with the usual run-up beside it, and Voltage](docs/screenshots/live.png) |

| Detail page | Compare planes |
|---|---|
| ![Detail page for one reading: the timeline across the full width, a bar per recent flight, green usual-range lines](docs/screenshots/detail.png) | ![Compare screen: two setups side by side, the median of each reading and a Difference column](docs/screenshots/compare.png) |

## What the widget shows

- **The report**, the home screen. It shows the last flight's result ("All clear", "{n} changes", "Learning {k} of 5"), when it landed ("Landed 4:31 PM", "6 min 37 s"), your limits, and a table: each reading for this flight, its usual range and its status. Before Wingman's first flight on a model it says "No report yet".
- **Today and Lifetime**, in the report's tile. The bottom line shows the counter: "Trigger SF↓", "Counting 3 s", "Flight logged", "Counted", "No trigger". Tapping the tile does nothing.
- **The detail page.** Tap a report row, or wheel to it and press Enter. It shows the flight's timeline across the full width, a bar for each recent flight at its real value, green lines for the usual range, and this flight in its status colour. "Next change" steps through the changes; "Back" returns.

The report rows, in order: Cylinder 1 max temp, Cylinder 2 max temp, Cylinder spread, Ground run-up RPM, Full-throttle RPM, Voltage sag, VFR 2.4G low, VFR 900M low, RSSI 2.4G low, RSSI 900M low. A row shows only when its sensor is picked.

The layout adapts to the slot:

| Slot (X20RS) | Shows |
|---|---|
| Full page, standard or full screen | The report and the Today / Lifetime tile |
| Full width, small height (784x132) | The flight's result, the readings that changed, Today / Lifetime |
| Half width, small height (388x132) | The flight's result and Today / Lifetime |
| Smaller cells | Today and Lifetime |

The widget follows the radio's own light or dark theme.

## Limits

Wingman speaks when a cylinder goes above 375°F (190°C) or the receiver voltage drops below 7.2 V. It waits 3 seconds before speaking and repeats every 5 seconds while it lasts. Both limits are adjustable.

## Live screen

Pick a **Live screen switch**. While it is on, you see the live screen before the flight: both cylinders, RPM with the plane's usual run-up beside it, and voltage. A cylinder over its limit turns red. After the flight, until the next engine start, the same switch shows the report. Tap anywhere except a button to flip between the live screen and the report. While the switch is on, tapping a row doesn't open the detail page; wheel to the row and press Enter instead.

## Change tracking

After each flight, every reading is compared with the plane's last 10 flights. A new high or low beyond the usual range is a change, shown in yellow or red by how far out it is. Wingman never compares against an average. The first 5 flights on a model are for learning.

When a flight ends with changes, a pop-up shows them, for example "297°, usual 268 to 276, up 21", with three choices: **Keep watching**, **New normal** or **Show details**.

- **Ground run-up RPM** is the median of the last 2 s of a 4 s full-throttle hold on the ground. "Short run-up" means it was held for less than 4 s. "No run-up" means there was none, or it ended less than 10 s before takeoff, so it was taken as the takeoff roll.
- **Full-throttle RPM** is the median RPM at full stick in the air, leaving out the first second of each run while the engine catches up. Below 10 s it says "Not enough data".
- Changing a sensor restarts only the readings it feeds.

## Plane setups

In the widget settings, the **Plane** section records:

- **Engine**: pick from the list (DA, DLE and GP engines), or "Other" and type its name in **Engine name**.
- **Propeller diameter** and **Propeller pitch**, in inches.
- **Setup note (optional)**: for example "New carb".

Changing any of these starts a new setup. Every flight records the setup it flew with. A new setup doesn't restart learning, so a prop change shows up as a change straight away.

## Compare planes

In the widget settings, tap **Compare planes**, then go back out of the settings, and the compare screen opens full screen with two setups side by side. The line under the button says "Tap, then go back to see Compare." Each side can be any plane, or an earlier setup of the same plane, such as the old prop against the new one, even long after the swap. Each reading shows the median of up to that setup's last 10 flights, and the **Difference** column shows right vs left. If a plane's current setup hasn't flown yet, its most recent flights stand in, marked "Earlier: 10 flights". A side with no flights shows "No flights yet". Full-throttle RPM from before 4.0.0 is left out, because the new rule reads about 85 RPM higher, so that row shows dashes until a plane has flights under the new rule. Each side shows its engine and prop ("DA-120, 26x10"), its note, and its flights and dates ("7 flights, Sep 3 to 9"). Turn the wheel, or tap the left or right half of the right-hand setup box, to step to the previous or next setup. Return, Enter, Exit, or a tap anywhere else goes back. As everywhere on Ethos, the wheel reaches the widget only after you've touched it once.

## How a flight is counted

1. The trigger switch turns **on** and stays on for the **trigger delay** (0 = count immediately). Released early, nothing is counted.
2. The flight is logged once. The switch has to go off and on again before another flight can count.
3. With **One count per power cycle** on (the default), only one flight is counted until the radio is switched off and on again.
4. A switch that is already on when the radio powers up does **not** count until it has been seen off once.

## Settings

Open the screen setup, tap the Wingman widget, then its settings. All settings belong to the **model**. The counter rows come first, then the **Wingman**, **Plane** and **Compare** sections.

| Row on the radio | What it does |
|---|---|
| Trigger switch | Any switch, switch position, logic switch or function switch |
| Trigger delay | Seconds the switch must stay on |
| One count per power cycle | On/Off, see above |
| Flights before Flight Counter | Flights this model made before you started counting. Added to Lifetime |
| Border | A frame around the widget |
| Undo last flight | Removes an accidental count. Pick the flight it names |
| Erase this model's flights | Starts the model's count over at zero. Setups are kept |
| Ignition switch (ends the flight) | The switch that tells Wingman the flight is over |
| Live screen switch | Shows the live screen, or the report after a flight |
| Temperature limit | Cylinder limit, °F or °C |
| Voltage limit | Receiver voltage limit |
| Sensors | Wingman finds sensors by name on its own. You can pick any sensor yourself, including one with another name or a calculated one, and your pick stays. To turn a reading off, set its sensor to "---": Wingman won't fill it again. Changing a sensor restarts that metric's history |
| Engine, Engine name, Propeller diameter, Propeller pitch, Setup note (optional) | Under **Plane**, see above. Engine name is greyed unless Engine is "Other" |
| Compare this plane with another | Tap **Compare planes**, then go back out of the settings to see the compare screen |

Undo and Erase happen when you leave Settings. Neither deletes anything from the log: both are recorded as correction lines.

## Renames and clones

- **Rename a model**: its counts and history stay with it.
- **Clone a model for a new plane**: the clone starts at zero.
- **Switch models** without a power cycle: the widget swaps to that model.

## Your data

```
scripts/
├── Wingman/            the widget (replaced when you install an update)
└── FlightCountData/    your flights (created by the widget, never shipped)
    ├── models.csv      one line per model
    ├── M1.csv          that model's flights, one line each
    ├── M1_wm.csv       that model's Wingman readings per flight
    ├── M1_setups.csv   that model's plane setups
    └── diag.csv        a short trouble log
```

- Updating the widget can't touch your flights: the install package has no `FlightCountData` folder.
- Flights are only ever **appended**. A glitch can at most lose the one line being written.
- If the log can't be read, the widget shows dashes and keeps retrying. It never shows or saves zeros over your counts.
- Flight Count 4 uses the same folder and format (FlightCountData 1.1), so a model's flight counts carry over between the two apps. Flight Count doesn't use setups. Use one app per model.
- If you go back to Wingman 3.1.0, its report keeps about 50 past flights instead of 80.

## Installation

Download `Wingman-v4.0.0.zip` from [Releases](https://github.com/gjawhar/Wingman/releases) (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `Wingman` folder into the radio's `scripts` folder so the path is `scripts/Wingman/main.lua`. Restart the radio afterwards.

If a `scripts/FlightCount2` folder is still there from Flight Counter 2, delete it: both use the same widget. Until it's gone, Wingman shows "Delete old folder".

## Requirements

FrSky Ethos 1.6 or 26 on a color-screen radio. Slot layouts were measured on the X20RS.

## Feedback

Found a bug, or something that doesn't behave the way you'd expect? Please open an issue on GitHub so fixes stay in one place: what happened, your radio and Ethos version. Attach `scripts/FlightCountData/diag.csv` and the model's `M*.csv` files.
