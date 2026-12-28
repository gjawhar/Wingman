# Wingman 4.6.0

The biggest Wingman update yet: it now follows your flight by itself, with a screen for before, during and after, and far fewer settings. This is the first public release since 3.1.0.

**Three screens that change on their own**

- **Start.** Your plane's picture, the cylinder temperatures, "Receiver power" with its voltage, and "Ignition" with the RPM. Your alarms stand beside the readings they belong to.
- **Flight.** Comes up when your timer starts, or at takeoff. The timer is on top with large readings below. With a fuel sensor and a tank size set, the fuel remaining is there too.
- **Report.** Comes up after landing. Flights today first, then every reading with the plane's usual range. If something changed, the radio beeps and vibrates once, and there is no window to close.

**Also new**

- **Always on.** There is no "Wingman assistant" switch any more. If it was off on a model, Wingman now works there too, and it finds your sensors by name. Its spoken alarms can start without you setting anything up.
- **Your other planes.** Tap a reading on the Report for its graph, its recent flights and the same reading on up to three other planes.
- **Graphs show the flight only**, and every color is explained in words on the same page.
- **Clearer alarms.** A short tone comes before every spoken number. The receiver voltage turns yellow 0.4 V above your alarm and red 0.2 V above it. Colors wait 2 seconds, so a reading on the edge doesn't blink.
- **Short settings.** Six rows in front, the rest in two groups: Sensors and Flight history. Pick your timer under "Flight screen timer".

**What works differently after the update**

- **Counting.** After a counted flight, the next one can count once the ignition has been off and the count switch has been off and on again. With no ignition switch set, one flight counts until the radio is switched off or another plane is loaded.
- **Full-throttle RPM learns again** over your next 5 flights, because the first second of each full-throttle run is now left out. The other readings keep their history.
- **Month, year and the 12-month chart** are now only in [Flight Count](https://github.com/gjawhar/FlightCount). It uses the same flight log. Use one of the two apps per model.
- **Gone:** the live screen switch, Undo last flight, Border, and the "Keep watching" and "New normal" choices.

Your flight counts, flight history and settings are kept.

Flown on an X20RS with Ethos 1.6.6. Also checked in FrSky's simulator on Ethos 26.2.1 (X20RS and X20S).

**Install:** download `Wingman-v4.6.0.zip` below (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `Wingman` folder into the radio's `scripts` folder so the path is `scripts/Wingman/main.lua`. Restart the radio afterwards.
