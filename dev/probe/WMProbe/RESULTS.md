# WMProbe results

Answers to the 13 probe questions in `WINGMAN_HANDOFF.md`. One column per run.

| Run | Date | Firmware | Log |
| --- | --- | --- | --- |
| FrSky Suite X20RS simulator | 2026-11-15 | Ethos 1.6.8 (board X20RS, 800x480) | `results/sim-1.6.8/` (log.txt, trace.csv), probe v1 then v2 |
| Real X20RS, Skywing model, **no plane powered** | 2026-11-16 | **Ethos 1.6.6**, serial 3658346A3233 | `results/radio-x20rs/` (log.txt, trace.csv), probe v2 |

The radio's API inventory is identical to the 1.6.8 simulator's. Everything "not available" in the sim is also not available on the radio.

## Answers

| # | Question | Simulator 1.6.8 | Radio 1.6.6 (no telemetry) | What it means for the build |
| --- | --- | --- | --- | --- |
| 1 | Keeps running off screen, how often? | **Yes.** Widget and task each wake about 61 per second, on screen or hidden. | **Yes.** Widget and task each wake **about 22 per second**, the same whether the widget is shown, hidden behind another home screen, or in its own settings form. Paint about 2 per second while visible, as requested. | Limits and logging can live in the widget. 22 wakeups a second is plenty for 2-second sampling and 3-second holds. |
| 2 | One widget takes touch, wheel and keys? | **Yes.** Wheel, Enter, Return and touch all reached one widget. Touch sends START twice and END once per tap; act on END. | Touch confirmed (every button fired by tap). Wheel and keys were not exercised on the radio; same firmware family as the sim. | One widget can own every screen. |
| 3 | Per sensor: value, unit, current or lost | Not testable. | **Names and "lost" state: yes.** The Skywing model knows 10 sensors by name: RxBatt (unit 2 = V, 2 decimals), RSSI 2.4G and RSSI 900M (unit 29 = dB), VFR 2.4G, VFR 900M and Rx VFR (unit 23 = %), ENGINE RPM (unit 39), LEFT TEMP and RIGHT TEMP (unit 22 = °F), ADC2 (V). With no plane each reports value nil, string "---", age -1, state false. **Live values still to be seen with the plane on.** | A sensor with no data is unmistakable: value nil and state false. Units come from the sensor, so °F vs °C is read, not guessed. |
| 4 | Speak a number with its unit, queued | Silent (no voice files in the sim). | **Yes.** Gihad heard three numbers spoken one after another from one tap on Speak (7.2 V, 385 °F, 7.1 V), so the speech queue works. | Speak the value only, as planned. |
| 5 | Dialog over another screen, three buttons | From the widget: yes, over another widget screen. From the task: no. | **From the widget: yes.** Armed on the probe screen, opened 15 s later over another screen, Dismiss permanently pressed 2 s after it appeared. | The pop-up is opened from the widget's wakeup. Not from the task. |
| 6 | Vibration and tone | Tone heard; cannot vibrate. | **Yes, both.** Tone and vibration felt. | |
| 7 | Switch brings a screen to the front and back | Not available. | **Not available** (`system.openPage` missing on 1.6.6). | Fallback: the pilot pages to the live screen by hand. |
| 8 | Read stick movement and throttle position | Yes. | **Yes.** Sticks and pots read by category and member. Ignition switch SF read, stored, and every flip logged. **Note:** the four stick values jitter by a few units even when untouched, about 3,000 units of summed movement per 10 s. | "Sticks still" needs a deadband of about 20 units per stick, not exactly zero. |
| 9 | Sensor picker with live value; list sensors; default names | Form built; live value followed the throttle. `getSources` missing. | **Form built** with switch, source, sensor, on/off, number, choice fields and a text button. RIGHT TEMP picked as the source; the live row showed "---" because there was no data. `getSources` missing, lookup by name works. Ethos calls `write` on every field change, same as the sim. | Pre-fill by trying the default names with `system.getSource(name)`. The pilot's actual names are ENGINE RPM, LEFT TEMP, RIGHT TEMP, RxBatt, RSSI 2.4G/900M, VFR 2.4G/900M. |
| 10 | Clock finer than one second | Yes, 1 ms. | **Yes, 1 ms.** | Hold times can be exact. |
| 11 | Sensor update rates | Not testable. | Not testable without the plane. Measured from the logs already (RPM 0.55 s, VFR 0.56 s, RSSI 0.33 s, voltage 0.27 s, temps 3.2 s). | |
| 12 | Memory and 360-segment line speed | 1.65 MB free, no drift. Line test 0 ms (desktop). | **1.55 MB of Lua RAM free, no drift over 7 minutes. 360 line segments take 64 ms.** | A timeline of 360 segments is affordable at 2 paints a second but leaves little room; draw about 150 segments. |
| 13 | Appending every 2 s is smooth and survives a power cut | About 1 ms per append, no failures. | **10 to 14 ms per append, no failures across 7 minutes.** On power-off the task received EVT_SHUTDOWN, `write` was called, and the last trace line before shutdown was intact; the file carried on after the restart. This was a normal power-off, not a pulled battery. | Append every 2 s is fine. Close the flight cleanly from the task's shutdown event; the boot-time check covers the rest. |

## Facts worth keeping

- The radio runs **Ethos 1.6.6**. `system.getSources`, `system.openPage` and `system.toast` do not exist. `system.registerTask`, `form.openDialog`, `form.addSensorField`, `lcd.isVisible`, `lcd.hasFocus`, `Source:age` and `TELEMETRY_ACTIVE` all exist.
- Units reported by the sensors: VOLT=2, CELSIUS=21, FAHRENHEIT=22, percent=23, dB=29, RPM=39.
- RSSI 2.4G and RSSI 900M share one appId (61697); VFR 2.4G and VFR 900M share 61456. Look them up by name, not appId.
- Event codes: EVT_KEY=0, EVT_TOUCH=1, EVT_SHUTDOWN=2; KEY_ROTARY_LEFT=4099, KEY_ROTARY_RIGHT=4100, KEY_ENTER_BREAK=33, KEY_EXIT_BREAK=35; TOUCH_START=16640, TOUCH_END=16641.
- The widget's event handler did not receive EVT_SHUTDOWN; the task's did.
- The probe's `write` is called on every settings change and again at shutdown.

## Probe changes made along the way

- v2: `write` no longer clears the live-value field. Ethos calls `write` on every field change, so v1 wiped the field after the first edit and the row froze at "---".

## Still open

- Question 3 live half and question 11: 30 seconds on the probe screen with the plane powered, then the Sensors button, then a look at the settings live row. Can be done at the field before the first Wingman flight.
