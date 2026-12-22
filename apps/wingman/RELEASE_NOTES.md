# Wingman 4.0.0

Wingman now watches your gas plane on every flight, with no switch to turn it on, and can compare one plane or prop with another.

- **Always on.** The "Wingman assistant" switch is gone. Spoken limits, the live screen and change tracking work on every model that has sensors picked. If you had the assistant off on a model, it is on after the update. Wingman fills in sensors by name on its own, so spoken limits can start without you picking anything, as soon as a cylinder temperature or receiver voltage sensor is found or picked.
- **The report is the home screen.** The last flight's report is always the home screen. Before Wingman's first flight on a model it says "No report yet".
- **Mini counter.** The report's Today / Lifetime tile now shows the counter's status on its bottom line ("Trigger SF↓", "Counting 3 s", "Flight logged", "Counted"). The month, year and 12-month chart are no longer part of Wingman. For those, put Flight Count on the model instead. Smaller widget slots show the flight's result and Today / Lifetime.
- **Live screen and report on one switch.** With the live screen switch on, you see the live screen before the flight and the report after it, until the next engine start. Tap anywhere except a button to flip between the two.
- **Redrawn detail page.** Any report row opens it. The timeline uses the full width, each of the last flights is a bar at its real value, green lines show the usual range, and this flight is drawn in its status colour.
- **Plane setups.** The widget settings have a Plane section. Pick the engine from the list, or "Other" and type its name. Enter the propeller diameter and pitch in inches, and add an optional setup note (for example "New carb"). Changing any of these starts a new setup, and every flight records its setup. A new setup doesn't restart learning, so you see the change right away.
- **Compare planes.** In the widget settings, tap "Compare planes", then go back out of the settings, and a screen opens with two setups side by side. Each side can be any plane, or an earlier setup of the same plane, such as the old prop against the new one. If a plane's current setup hasn't flown yet, its most recent flights stand in. Each side shows the median of up to its last 10 flights, with a Difference column (right vs left).
- **Steadier full-throttle RPM.** The first second of each full-throttle run in the air is now left out, because the RPM reads low while the engine catches up. The Full-throttle RPM row relearns over your next 5 flights ("Learning 1 of 5" and on). The other rows keep their history. Compare leaves out full-throttle RPM from before 4.0.0, because the new rule reads about 85 RPM higher. That row shows dashes until a plane has flights under the new rule.
- **Sensor changes are tracked per reading.** Changing a sensor restarts only the readings that sensor feeds. For example, a new RPM sensor restarts Ground run-up RPM and Full-throttle RPM.
- **Cylinder over its limit turns red on the live screen.**

Also includes a faster start on models with a long flight history. Wingman 4 and Flight Count 4 share `FlightCountData` (data format 1.1), so a model's flight counts carry over when you move it from one app to the other. Flight Count doesn't use setups. Use one app per model. Your flight counts and Wingman history in `FlightCountData` are kept.

If you go back to Wingman 3.1.0, its report keeps about 50 past flights instead of 80.

Install: download `Wingman-v4.0.0.zip` below (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `Wingman` folder into the radio's `scripts` folder so the path is `scripts/Wingman/main.lua`. Restart the radio afterwards.
