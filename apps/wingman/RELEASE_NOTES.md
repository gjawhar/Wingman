# Wingman 4.6.0

A simpler Wingman: fewer settings, plainer words, and each thing shown once, where you need it.

- **Start.** "Receiver power" replaces "Plane power". Your alarms stand beside the readings they belong to ("375° alarm", "7.2 V alarm").
- **Flight.** One layout: the timer on top, large readings below. With a fuel sensor and a tank size set, the fuel remaining stands beside the timer. The timer turns yellow with a minute left ("Land soon") and red at zero ("Over time").
- **Receiver battery.** Yellow "Receiver battery low" at 0.4 V above your voltage alarm, red "Receiver battery critical" at 0.2 V above it.
- **Steadier colors.** Every color waits 2 seconds before it comes or goes, so a reading on the edge never blinks.
- **Alarms.** A short warning tone now comes before every spoken number. Wingman says "alarm" everywhere, no longer "limit".
- **Report.** Flights today comes first and lifetime is small. After landing there is a beep and a vibration when something changed, and no window to close.
- **Other planes.** Tap a reading: under its graph you see the same reading on up to three other planes. This replaces the Compare page.
- **Settings.** 19 rows instead of 36: six in front, the rest in two groups that open with a tap (Sensors, Flight history). A sensor row set to "---" stays empty.
- **Counting.** One count per flight, then Wingman waits until the ignition has been off. With no ignition switch set, one flight counts until the radio is switched off or another plane is loaded.

Gone: engine, propeller and setup note, the Compare page, Undo last flight, tuning labels, the big-timer layout, "Find sensors", the sensor on/off switches, the Border setting and the after-landing window.

Your flight counts, history and settings are kept.

Install: download `Wingman-v4.6.0.zip` below (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `Wingman` folder into the radio's `scripts` folder so the path is `scripts/Wingman/main.lua`. Restart the radio afterwards.
