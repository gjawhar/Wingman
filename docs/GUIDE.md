# Wingman guide

Every screen, setting and rule in detail. New to Wingman? Start with the [front page](../README.md): what it is, the download and how to install it.

It has three screens and moves between them by itself: **Start** before the flight, **Flight** in the air and **Report** after landing. Tap a name at the top to look at another one.

## Start

<img src="screenshots/wingman/start.png" width="640" alt="Start screen: the plane's picture, two cylinder temperatures, Receiver power on and Ignition live, Ready to start">

- The model's picture, each cylinder's temperature and the radio battery.
- **Receiver power** turns green when the receiver's telemetry arrives, with the receiver's voltage in it. "No signal" means the plane is off or out of reach.
- **Ignition** turns green when the ignition switch is on, with the engine's RPM in it.
- Your alarms stand beside the readings they belong to: "375° alarm", "7.2 V alarm".
- "Ready to start", then how long the engine has been running.

Flight comes up when the timer starts, or at takeoff.

## Flight

<img src="screenshots/wingman/flight.png" width="640" alt="Flight screen: time remaining, fuel remaining, both cylinder temperatures, RPM and receiver voltage">

- The timer on top: **Time remaining**, **Land soon** (yellow) in the last minute, **Over time** (red) at zero. With no timer picked it shows the flight time.
- With a fuel sensor and a tank size set, the fuel beside it in percent and ml: **Fuel low** (yellow) at 30%, **Fuel critical** (red) at 15%.
- Large readings below: the cylinders, RPM and the receiver's voltage.

Colors wait 2 seconds before they come or go, so a reading on the edge doesn't blink. After a dip, the receiver voltage's color can take about 10 seconds to go.

## Report

<img src="screenshots/wingman/report.png" width="640" alt="Report after a flight: 3 flights today, 2 changes, and every reading with its usual range and status">

After landing: flights today, the result ("All clear", "3 changes", "Learning 3 of 5") and the lifetime count, then every reading with this flight's value, its usual range and its status. If something changed, the radio beeps and vibrates once.

Tap a reading for its own page: the graph of the flight, a bar for each recent flight, and the same reading on up to three other planes on the radio, the most recently flown first. "Back" returns.

<img src="screenshots/wingman/reading.png" width="640" alt="Cylinder 2's own page: the graph of the flight, bars for the last 12 flights and the same reading on two other planes">

The readings: Cylinder 1 max temp, Cylinder 2 max temp, Cylinder spread, Ground run-up RPM, Full-throttle RPM, Voltage sag, VFR 2.4G low, VFR 900M low, RSSI 2.4G low, RSSI 900M low. One shows only when its sensor is set.

- Each flight is compared with the plane's last 10 flights. A new high or low beyond the usual range is a change, yellow or red by how far out it is. The first 5 flights on a model are for learning.
- **Ground run-up RPM** is the median of the last 2 s of a 4 s full-throttle hold on the ground. "Short run-up" means it was held for less than 4 s. "No run-up" means there was none, or it ended less than 10 s before takeoff.
- **Full-throttle RPM** is the median RPM at full stick in the air, leaving out the first second of each run. Below 10 s it says "Not enough data".
- Changing a sensor restarts only the readings it feeds.

| Slot (X20RS) | Shows |
|---|---|
| Full page, standard or full screen | Start, Flight and Report |
| Full width, small height (784x132) | The flight's result, the readings that changed, Today / Lifetime |
| Half width, small height (388x132) | The flight's result and Today / Lifetime |
| Smaller cells | Today and Lifetime |

The Report on the standard full page, with Ethos's own bars:

<img src="screenshots/wingman/report-standard.png" width="640" alt="The Report on the standard page, under the model name and above the Ethos tool bar">

Two full-width small slots, one above the other:

<img src="screenshots/wingman/small.png" width="640" alt="Two full-width small slots with the flight's result, the readings that changed, Today and Lifetime">

The widget follows the radio's own light or dark theme.

## Alarms

<img src="screenshots/wingman/alarm.png" width="640" alt="Flight screen with cylinder 2 too hot in red and the receiver battery low in yellow">

Wingman speaks when a cylinder goes above the **temperature alarm** (375°F, 190°C) or the receiver voltage drops below the **voltage alarm** (7.2 V): a short tone, then the number. It waits 3 seconds before speaking and repeats every 5 seconds while it lasts. On screen the receiver's voltage goes by the number shown: with a 7.2 V alarm, 7.4 is yellow (**Low**), 7.3 is red (**Very low**) and 7.2 or less is red (**Critical**). A different alarm moves all three with it.

## How a flight is counted

1. The switch under **Count a flight when** turns on and stays on for the time under **After it stays on for** (0 = count immediately). Released early, nothing is counted.
2. The flight is logged once. The next one can count after the ignition has been off and the switch has been off and on again. With no ignition switch set, one flight counts until the radio is switched off or another plane is loaded.
3. A switch that is already on when the radio powers up does not count until it has been seen off once.

## Settings

Open the screen setup, tap the Wingman widget, then its settings. All settings belong to the model.

<img src="screenshots/wingman/settings.png" width="640" alt="Wingman's settings on the radio">

| Row on the radio | What it does |
|---|---|
| Count a flight when | Any switch, switch position, logic switch or function switch |
| After it stays on for | Seconds the switch must stay on |
| Ignition switch | Tells Wingman the ignition is on, and that the flight is over when it goes off |
| Flight screen timer | The Ethos timer shown on Flight |
| Temperature alarm | Cylinder temperature, °F or °C |
| Voltage alarm | Receiver voltage |
| **Sensors** (tap to open) | One row per sensor, plus Fuel sensor and Tank size. Wingman finds sensors by name on its own. You can pick any sensor yourself, including a calculated one, and your pick stays. A row set to "---" stays empty |
| **Flight history** (tap to open) | Flights before Wingman: flights made before you started counting, added to Lifetime. Delete all flights: starts the count over at zero, when you leave Settings |
| Version | The installed version |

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
    ├── M1_setups.csv   plane setups from Wingman 4.0 to 4.5 (kept, no longer used)
    └── diag.csv        a short trouble log
```

- Updating the widget can't touch your flights: the install package has no `FlightCountData` folder.
- Flights are only ever **appended**. A glitch can at most lose the one line being written.
- If the log can't be read, the widget shows dashes and keeps retrying. It never shows or saves zeros over your counts.
- Flight Count 4 uses the same folder and format (FlightCountData 1.2), so a model's flight counts carry over between the two apps. Use one app per model.
- If you go back to Wingman 3.1.0, its report keeps about 50 past flights instead of 80.

## About the pictures

Taken with Wingman 4.6.1 on FrSky's X20RS simulator, Ethos 26.2.1. The flights and readings in them are made up. To take them again after a change, run the "README pictures" workflow (`dev/qa/readme_shots/`).
