# Wingman

Wingman: your gas plane's health. A free FrSky Ethos widget that watches your engine and your link on every flight, tells you when something changes, and counts your flights.

<img src="docs/screenshots/wingman/flight.png" width="640" alt="Flight screen: time remaining, fuel remaining, both cylinder temperatures, RPM and receiver voltage">

## Download and install

**[Download the latest Wingman](https://github.com/gjawhar/Wingman/releases/latest)**: on that page, pick `Wingman-v4.6.1.zip` (not "Source code").

1. Install the ZIP with FrSky Suite 2.0+. Or unzip it and copy the `Wingman` folder into the radio's `scripts` folder, so the path is `scripts/Wingman/main.lua`.
2. Restart the radio.
3. On your gas plane's model, add a full-page screen and choose **Wingman** as its widget.
4. Open the widget's settings and pick a switch under **Count a flight when**. Wingman finds your sensors by name on its own. You can pick any of them yourself under **Sensors**.

The first 5 flights on a model are for learning what is usual for that plane. The alarms work from the first flight.

**Updating?** Install over the old version. Your counts, flight history and settings are kept, also from Wingman 3. If a `scripts/FlightCount2` folder is still there from Flight Counter 2, delete it: both use the same widget. Until it's gone, Wingman shows "Delete old folder".

## Does it fit your radio?

- A FrSky radio with a **color screen** and **Ethos 1.6 or 26**. Flown on an X20RS with Ethos 1.6.6. Also checked in FrSky's simulator on Ethos 26.2.1 (X20RS and X20S).
- **Telemetry sensors** for the readings you want: cylinder temperatures, engine RPM, receiver voltage, fuel. A reading shows only when its sensor is set.

## What you get

It has three screens and moves between them by itself. Tap a name at the top to look at another one.

**Start**, before the flight: each cylinder's temperature, the receiver's power and voltage, the ignition and RPM, with your alarms beside them.

<img src="docs/screenshots/wingman/start.png" width="640" alt="Start screen: the plane's picture, two cylinder temperatures, Receiver power on and Ignition live, Ready to start">

**Flight**, in the air: your timer on top, with the fuel beside it if you have a fuel sensor, and large readings below. This is the picture at the top of the page.

**Report**, after landing: every reading with this flight's value, its usual range and its status. If something changed, the radio beeps and vibrates once.

<img src="docs/screenshots/wingman/report.png" width="640" alt="Report after a flight: 3 flights today, 2 changes, and every reading with its usual range and status">

**A page for each reading**: tap one for the graph of the flight, a bar for each recent flight, and the same reading on up to three other planes.

<img src="docs/screenshots/wingman/reading.png" width="640" alt="Cylinder 2's own page: the graph of the flight, bars for the last 12 flights and the same reading on two other planes">

**Spoken alarms**: Wingman speaks when a cylinder gets too hot (375°F, 190°C) or the receiver voltage drops too low (7.2 V). You can change both.

<img src="docs/screenshots/wingman/alarm.png" width="640" alt="Flight screen with cylinder 2 too hot in red and the receiver battery low in yellow">

**A flight counter**: today and lifetime, counted from the switch you choose. For the month, the year and the 12-month chart, put [Flight Count](https://github.com/gjawhar/FlightCount) on the model instead. Use one app per model. Both share the same counts.

The flights and readings in the pictures are made up.

## More

- **[The full guide](docs/GUIDE.md)**: every setting, how a flight is counted, what each reading means, smaller widget sizes, and where your data is kept.
- **[What changed in each version](https://github.com/gjawhar/Wingman/releases)**
- The code, design notes and tests are in [`dev`](dev).

## Feedback

Found a bug, or something that doesn't behave the way you'd expect? Please open an issue on GitHub so fixes stay in one place: what happened, your radio and Ethos version. Attach `scripts/FlightCountData/diag.csv` and the model's `M*.csv` files.
