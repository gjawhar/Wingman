# Wingman build design

How Wingman is built. The requirements are in `WINGMAN_HANDOFF.md`; the probe answers are in
`probe/WMProbe/RESULTS.md`. This document turns both into decisions that can be checked before any
code is written. It is delivered in parts.

- Part 1: what runs where, the flight states, the files on the card (this version)
- Part 2: screens and navigation
- Part 3: the edge-case pass

All three parts are written and every decision in them is taken (2026-11-16). The build starts
with the replay harness described in section 19.

**Identity (decided 2026-11-16):** Wingman is Flight Counter version 3. Same repo, same widget key
`flcnt20`, same data folder `FlightCountData`, version 3.0.0. The displayed name changes to
"Wingman" and the install folder on the radio changes from `FlightCount2` to `Wingman` (the ZIP
manifest names the new folder). Because the key is unchanged, an old `FlightCount2` folder left
beside the new one would register the same widget twice, so: the install notes say to delete the
old folder, and Wingman checks at boot for `SCRIPTS:/FlightCount2/main.lua` and, if it is there,
shows "Delete the old FlightCount2 folder from scripts" on the status line until it is gone. The
data folder is untouched by all of this. Out of the box it behaves exactly like Flight Counter 2: the assistant (limits, live
screen, change tracking, pop-up) is **off by default** and is switched on in settings.

Numbers in this document come from the radio run of 2026-11-16 on Ethos 1.6.6 unless stated.

---

## Part 1

### 1. What runs where

**One widget, no background task.** Everything Wingman does runs inside the existing Flight Counter 2
widget, in the same folder, under the same key `flcnt20`, as version 3.0.0 with the displayed name
"Wingman". The probe showed the widget
keeps waking about 22 times a second whether it is on screen, behind another home screen, or in
its own settings form. That is enough for 2-second sampling, 3-second holds and the in-flight
alerts, so nothing needs a task.

The probe also showed the background task can not open a dialog on this firmware. The only thing a
task could add is a "radio is shutting down" event. The widget gets an equivalent: Ethos calls the
widget's save hook on shutdown (seen in the radio log), and Wingman flushes its unsaved rows from
there. Anything that still gets lost is caught by the boot-time check described in section 4.

Dropping the task also removes a setup step: nothing to enable under Model > Lua.

**What is added to the widget:**

| Piece | New or changed | Job |
| --- | --- | --- |
| Counter (today's code) | unchanged | Counts flights exactly as 2.0.1 does. Wingman reads its state; it never changes it. |
| Flight tracker | new | Follows the plane from engine start to engine kill, collects samples, decides when a flight starts, ends and is closed. |
| Sampler | new | Reads the sensors, keeps the worst value per 2-second window, writes the trace. |
| Limits | new | The spoken high-temperature and low-voltage alerts. |
| History | new | Reads past flights, builds the usual range per metric, flags new highs and lows. |
| Screens | new | Report, live, detail and the pop-up. The home screen gets only the small result mark. |
| Settings | extended | A Wingman section below the counter's rows. |
| Input handler | new | Touch, wheel and keys. The counter never had one. |

**Shared state.** Like the counter, every Wingman piece keeps its state at module level, so two
Wingman widgets on one model see one flight, one history and one pop-up. The widget instance only
remembers which screen it is showing.

**Wakeup budget.** On each wakeup (about 22 per second):

- the counter's existing poll, unchanged;
- a read of voltage and VFR to keep the worst value of the current window, and of RPM and throttle
  for engine and run-up detection. These are plain value reads, a few microseconds each;
- every 2 seconds: read everything, append one trace row (10 to 14 ms measured), update the
  running flight summary;
- the limit checks, on the values just read;
- a repaint request at most twice a second, and at once on a state change.

Nothing reads a file inside a paint. File reads at boot and at model change are chunked across
wakeups, as the probe's own boot dump was, so no single wakeup does more than a few kilobytes.

**The master switch** is a setting, "Wingman assistant: On / Off", **default Off**. Off is Flight
Counter exactly as today: no sampling, no limits, no live screen, no result mark, no Wingman rows
below the switch in settings. On enables all of it; change tracking additionally waits for the
ignition switch, as before. Turning it Off later deletes nothing.

### 2. Engine, telemetry and inputs

These are the signals the flight tracker is built from. Each has a defined meaning and a defined
fallback.

| Signal | Meaning | Source | If the source is missing |
| --- | --- | --- | --- |
| Telemetry current | The receiver link is up | Ethos's own telemetry-active flag, which the probe read | n/a, always present |
| Sensor has data | This sensor sent a value since power-up and is current | value present and the sensor's state flag true. With no plane the probe showed value nil, state false, age -1 | treated as "no data" |
| Dropout | Telemetry not current, or current again for less than 2 s | the flag above plus a timer | n/a |
| Engine running | RPM above 1,000 for 2 s | RPM sensor | ignition switch not in the kill position; failing that, flight in progress |
| Engine stopped | RPM reads zero for 3 s. Zero readings shorter than that are ignored (the logs show gaps up to 1.6 s) | RPM sensor | ignition switch moved to the kill position |
| Ignition kill | The chosen switch position is active | a switch-position pick in settings, for example "SF↑". The probe stored and read one | change tracking off, status line says to set one |
| Throttle full | Throttle stick at 95 % of travel or more | the throttle analog, read by category and member as the probe did | n/a, always present |
| Sticks still | For 2 s running, no wakeup saw more than 20 units of movement on any of the four sticks. The probe measured a few units of jitter on untouched sticks, so exactly zero is never reached | the four stick analogs | n/a |
| Takeoff | The counter's trigger switch went on (its delay timer started). Gihad's trigger is a logic switch that flips at takeoff; the delay only decides whether the flight counts | the existing counter's timer | the counter's own rules apply |
| Flight counted | The counter's delay ran out with the trigger still on | the existing counter | a flight never counted is dropped at the kill: nothing written (changed 2026-11-20) |

Temperature unit comes from the sensor itself (the probe read unit code 22, degrees F, from LEFT
TEMP and RIGHT TEMP). The high-temperature default switches to 190 °C when a cylinder sensor
reports Celsius. Nothing is converted.

### 3. The flight, state by state

A flight passes through these states. Only one transition happens per wakeup.

```
 Idle ──engine running──> Ground ──counter counts──> Flight ──end──> Ended ──pop-up or dismissed──> Closed
   ^                        │                                                                        │
   └───engine stopped and───┘                                                                        │
       no count yet                                                                   power cycle ───┘
```

**Idle.** Wingman waits. Nothing is sampled. Limits do not speak (there is no engine data).
Leaves when the engine is running.

**Ground.** The engine runs but the plane has not taken off. Sampling runs and the trace is written.
This is where the ground run-up is detected: the throttle held full for 4 s or more (Gihad,
2026-11-20: a 4 s hold had the engine still spooling at 3 s). The value is the median of the hold's
last 2 s. Holds are remembered; at the takeoff the hold still running, or one that ended less than
10 s before the trigger, is the takeoff roll and is dropped; the last remaining hold wins. Changed
2026-11-20 after the first field test found takeoff and in-air bursts winning. If the engine stops here, Wingman goes back to Idle but keeps everything
collected so far. A restart continues the same record.
Leaves for Flight when the counter's trigger goes on: that is the takeoff.

**Flight.** From the takeoff. If the trigger goes off again before the counter's delay ran out,
the takeoff was aborted and Wingman goes back to Ground. If the engine is killed before the counter
ever counted, it was not a flight by the counter's rule and nothing is written. Everything is sampled: cylinder temperatures,
RPM at full throttle, voltage, VFR and RSSI per band. Dropouts are counted for the link metric.
Limits speak when their condition holds.
Leaves for Ended when the ignition kill position becomes active, or when telemetry has been gone
for 10 s.

**Ended.** The engine is off or the plane is off. Sampling of temperature and RPM stops, so a zero
RPM is never recorded as a new low. The summary is computed from what was collected, compared
with history, and the result decided: all clear, N changes, learning, or incomplete. The summary
row is written now, before anything is shown. Then Wingman waits for the sticks to be still for 2 s
and shows the pop-up if there is anything to show.
Leaves for Closed when the pop-up is answered or was not needed.

**Closed.** The flight is written and the pop-up is done. The counter's one-count-per-power-cycle
rule means nothing more is tracked until the radio is power cycled, even if the engine runs again.
Limits still speak in this state if the engine runs, because they do not depend on a flight.
Leaves for Idle at power-up.

**Three things that cut across states:**

- *Power-off or model change at any point before Closed.* The trace on the card is all that
  survives. At the next start of that model, Wingman finds the trace without a matching summary,
  writes a summary marked incomplete, and leaves it out of the history. The report shows it as
  "Incomplete flight, not compared".
- *The Wingman switch set to Off mid-flight.* The flight is abandoned as incomplete.
- *The ignition kill switch not set.* Ground and Flight still happen, limits still speak, the
  trace is still written, but the flight ends only by the 10-second telemetry rule and the result
  is "not compared". The home status line says to set the switch.

### 4. Files on the card

Everything stays in `FlightCountData/`, beside the counter's files, so an install or update can
never touch it. The counter's own files are not changed in any way. The model key `M<n>` from the
counter's index is reused, so a renamed or re-filed model keeps its Wingman history by the same
rules the counter already follows, and a copied model starts empty.

**Per model, two new kinds of file:**

`M<n>_wm.csv`, the flight log. Append-only, one row per event. Small: about 150 bytes per flight.

| Row kind | Written when | Carries |
| --- | --- | --- |
| `flight` | the flight closes, or an incomplete one is recovered at boot | the counter's timestamp for the flight, duration, every metric's value or blank, the limit-reached flags, which metrics were flagged yellow or red, complete or incomplete |
| `shown` | the pop-up was displayed | the flight's timestamp |
| `adopt` | New normal was pressed | the flight's timestamp and the list of metrics adopted |
| `sensor` | a metric's sensor is set or changed in settings | the metric and the sensor name |

Everything the history needs is derived from this file when the model loads, never stored twice:

- The *usual range* of a metric is the lowest and highest value among the last 10 complete flights
  that have a value for it, counted back from the newest, after the metric's most recent `sensor`
  row. A value that was flagged in its flight is left out, unless an `adopt` row after it covers
  the metric, or it is the third flagged flight in a row for that metric, in which case it and the
  ones after it count.
- The ground run-up range is the same, over the last 10 flights that had a run-up.
- *Learning* is on while fewer than 5 complete flights exist after the newest `sensor` row for that
  metric. Shown as "Learning 3 of 5".
- A pop-up that was never shown (no `shown` row after the `flight` row) counts as dismissed. Nothing
  is shown later; the home screen's result mark carries the result (decision 2).

`M<n>_t<k>.csv`, the trace, with `k` from 1 to 5. One file per flight, reused round-robin so the
last five flights keep their timeline. The first line names the flight by the counter's timestamp
and the sensors in use; every later line is one 2-second sample: time, RPM, each temperature,
voltage, VFR and RSSI per band, throttle position, and a telemetry-current flag. About 50 bytes a
row, so a 15-minute flight is about 22 KB and the five files together stay under 150 KB per model.

The trace is written as samples arrive. A file whose first line names a flight that has no
`flight` row in the log is an unfinished flight, and the boot-time check turns it into an
incomplete summary. The in-memory copy of the current flight's samples is what the summary is
computed from; the file is only read back at boot or for the detail view's timeline.

**Writing and failure.** Same approach as the counter: append-only rows, an in-memory queue for
rows that failed to write, a retry every second, and "Can't write flight data - retrying" on the
status line while the queue is not empty. The queue is flushed from the shutdown save hook.
A write failure never stops sampling, alerts or counting.

**Sizes.** At one flight a day, the flight log grows about 55 KB a year. The counter's existing
log and index are untouched. Nothing is ever rewritten except the counter's own index, as today.

### 5. Decisions taken (2026-11-16)

1. **No background task.** Wingman runs entirely in the widget. Agreed.
2. **A pop-up that never got shown** before power-off is not shown later. The home screen's
   result mark is the only trace, and the flight counts as dismissed. Agreed.
3. **Spread** is the difference between the two cylinders' maximum temperatures over the flight.
   Agreed.

### 6. Assumptions made in this part

Say so if any of these is wrong.

- Throttle "full" is 95 % of stick travel or more.
- "Typical" RPM means the median of the readings, not the average.
- "Sticks still" uses a deadband of 20 units out of 1,024 per stick.
- A ground session with no counted flight writes nothing, run-up included.
- The high-temperature alert's "engine running" test uses the RPM rule above, and falls back to
  the ignition switch, then to flight-in-progress, in that order.
- Two widgets on one model: either can show the pop-up; the first to reach it does, and the other
  sees it as already shown.

---

## Part 2: screens and navigation

Source for the layouts: the six wireframes in the Claude Doc "Wingman requirements v2" (read on
2026-11-16; its text is saved as `docs/wingman-requirements-v2.txt`). Sizes are for the X20RS full
page, 784 x 294 px. Fonts are the built-in Ethos sizes the counter already uses: XS 15 px tall,
S 18, STD 25, L 27, XL 37, XXL 49. Bold exists up to L; XL and XXL use the counter's drawn-twice
bold. Colours follow the counter's palette, which already switches with the Ethos dark and light
theme. Every colour sits beside a word, drawn as the wireframes do: a small square in the status
colour, then the word.

Where a wireframe asks for something Ethos cannot draw, this part says so and gives the nearest
thing. There are two such places, both in section 12.

### 7. One widget, four views and a dialog

The widget paints one of four views in its own area. Which one is a per-widget choice; the data
behind them is shared.

| View | When it shows | How you leave |
| --- | --- | --- |
| Home | Default. The counter's screen as today, plus the result mark. | Tap the result mark, or press Enter while the widget has focus, to open the Report. |
| Report | Opened from Home or from the pop-up's Show details button. | Back or Return goes to Home. Enter or a tap on a row opens that metric's Detail. |
| Detail | Opened from a Report row. | Back or Return goes to the Report. Next change steps through the flagged metrics. |
| Live | Forced while the live switch is on. | Goes back to the previous view when the switch goes off. Return, Enter or a tap also leave it, until the switch is cycled. |

**Every view answers the wheel, Enter, Return and touch.** Decided 2026-11-16: no screen is
touch-only or key-only.

| View | Wheel | Enter | Return | Tap |
| --- | --- | --- | --- | --- |
| Home | left to Ethos (moves between widgets) | opens the Report when the widget has focus | left to Ethos | on the result mark: opens the Report |
| Report | moves the highlight down the rows and onto Back | opens the highlighted row's Detail, or Back | Home | on a row: its Detail; on Back: Home |
| Detail | moves between Next change and Back | presses the highlighted button | Report | on a button: presses it |
| Live | nothing to select; the wheel is left to Ethos | leaves Live until the switch is cycled | same as Enter | anywhere: same as Enter |
| Pop-up | Ethos's own dialog handling: the wheel moves between the three buttons | presses the highlighted button | Ethos's own: closes as Keep watching | on a button: presses it |
| Settings | Ethos's own form handling | | | |

The pop-up is not a view. It is a standard Ethos dialog opened over whatever the radio is showing,
as the probe did, and it needs no view to be visible.

**Input rules, the same on every view:**

- The scroll wheel moves the highlight: between rows and the Back button on the Report, between the
  two buttons on the Detail, between the pop-up's buttons. On Home it does nothing of Wingman's,
  so Ethos keeps using it to move between widgets.
- Enter activates the highlighted thing. A tap does what Enter does on the thing tapped. Taps act
  on the touch-end event, as the probe did, because Ethos sends the start event twice.
- Return goes one level up: Detail to Report, Report to Home. On Home, Return is left to Ethos.
- The widget reports a key as handled only when it did something with it. Everything else goes back
  to Ethos, so long presses, page switching and the widget menu keep working.

Ethos only sends keys to a home-screen widget that has focus. While the widget has focus on Home,
the result mark gets a thin frame in the accent colour, so it is clear that Enter will open the
Report. On the Report and Detail the highlighted row or button is the focus indicator.

**Since the radio cannot switch pages by code** (no openPage on 1.6.6), the Live view and the
Show details button only act on a Wingman widget that is on the visible page:

- The live switch forces the Live view on every Wingman widget. If none is on the visible page,
  nothing is seen until the pilot pages to one, which then shows Live at once.
- Show details on the pop-up closes the dialog and sets every Wingman widget to the Report. If
  the Wingman page is not the one on screen, the Report is waiting there when the pilot pages to it.

### 8. Home: the result mark

As the wireframe: nothing on the counter screen moves. The last-flight time at the top right slides
left by the width of the mark, and the mark sits at the far right on the same line: a small square
in the status colour and a word in the small bold font.

| Mark | Colour | When |
| --- | --- | --- |
| All clear | green | the last flight was compared and nothing was flagged |
| 2 changes | yellow | only yellow flags |
| 2 changes | red | at least one red flag, or a limit was reached in flight |
| Learning 3 of 5 | grey | no metric could be compared yet (a new plane). One metric still learning while the others were judged shows All clear here and "Learning" on that row of the report (changed 2026-11-20) |
| Not compared | grey | the last flight was incomplete, or had no ignition switch set |
| no mark | | no Wingman flight on this model yet, or the assistant is Off (the default) |

The status line keeps the counter's messages and gains two of Wingman's, placed below the counter's
error messages and above its idle text: "Set the ignition switch in widget settings" and "Can't
write flight data - retrying".

Smaller slots keep the counter's layouts. The full-width-short and half-page layouts show the mark
as square and word at the right end of the status line when it fits. The small and tiny layouts
show no mark; there is no room for a word, and a colour without a word is not allowed.

### 9. Report

As the wireframe: a narrow panel on the left, a table on the right, a vertical rule between.

**Left panel, 170 px:** "Flight" in grey, the flight number in the large font, the result in bold
("3 changes", "All clear", "Learning 3 of 5", "Incomplete"), then "Limits" in grey with the two
limits as words, "375 degrees" and "7.2 volts", and a Back button at the bottom. A limit that fired
this flight is shown in red with "reached" after it.

**Table, from x 194 to the right edge:** column heads Metric, This flight, Usual, Status in the
smallest font, then one row per tracked metric, 23 px apart in the small font. Row order never
changes; a switched-off metric or one with no sensor is left out:

1. Cylinder 1 max temp
2. Cylinder 2 max temp
3. Cylinder spread
4. Ground run-up RPM
5. Full-throttle RPM
6. Voltage sag
7. VFR 2.4G low
8. VFR 900M low
9. RSSI 2.4G low
10. RSSI 900M low

Ten rows at 23 px fill the height exactly, with one line left for the hint "Scroll wheel moves
between rows; Enter or a tap opens the detail view" in the smallest font. With one cylinder, rows 2
and 3 go and row 1 reads "Cylinder max temp". With a single-band receiver, rows 8 and 10 go and
rows 7 and 9 read "VFR low" and "RSSI low", as in the wireframe.

Values carry their unit as the sensor reports it: "318°", "6,790", "0.5 V", "94%", "58 dB". The
status column is a square in the status colour and a word; a flagged row's value and status are
bold, as drawn:

| Status | Colour | Meaning |
| --- | --- | --- |
| Normal | green | inside the usual range |
| Up 33°, Down 140 | yellow or red by the step in the handoff | beyond the range by that much |
| Limit reached | red | the in-flight alert fired for this metric |
| Adopted | grey | the change was accepted with New normal; the value now counts as usual |
| No data | yellow | the sensor is set but sent nothing all flight |
| Learning 3 of 5 | grey | not enough history yet |
| Not compared | grey | incomplete flight, or no run-up this time |

The wireframe shows "Usual" as one number. Decided: the column shows the range of the last 10
flights, "270–303", and "Up 15°" is measured from the edge of that range. A dash while learning or
with no data.

The highlighted row has a tile background. Enter or a tap on any row, flagged or not, opens its
Detail.

### 10. Detail

As the wireframe: one metric, a headline, a full-width timeline, a trend strip below it, buttons at
the bottom right.

**Headline**, small bold: "Cylinder 2 temp, flight 47: above usual for 4:10 of 8:00". For a metric
that is a single number (run-up RPM, voltage sag) the headline gives the value and the usual range
instead. "Change 1 of 3" at the top right in grey when the view was reached through a flagged row;
nothing otherwise.

**Timeline**, 480 px wide, from engine start to ignition off, with the moment the counter counted
marked by a dotted vertical line and the three x labels "Engine start", "Flight counted",
"Ignition off". The usual range is a shaded band, the alarm limit a dashed line where the metric
has one. The value is one line; the stretch outside the usual range is drawn in the status colour
and thicker. At most 150 segments are drawn: a 15-minute flight has 450 samples, so every third is
used. The probe measured 64 ms for 360 segments, and 150 keeps a paint well inside budget. For
run-up RPM the timeline covers the ground portion with the hold marked; for voltage sag it is the
voltage trace with the sag moment marked.

**Trend strip**, bottom left: the last 12 flights of this metric as small bars, this flight's bar
in its status colour, labelled "Max temp, last 12 flights". Flights that were flagged and not
adopted are drawn hollow. Beside it, one line of reading in the small font: "First flight outside the usual
range." when the previous three flights sat inside the range, "Moving this way for 3 flights." when
they climbed or fell toward the new value, "In and out over the last 3 flights." otherwise (reworded
2026-11-17: "Sudden change" read as a verdict); for a cylinder metric it adds whether the other cylinder moved
("Cylinder 1 is unchanged").

**Buttons**, bottom right: Next change, then Back. The wheel moves between them, Enter presses,
Return is Back. Next change is absent when there is no next change, and wraps from the last change
to the first. For a flight older than the last five, the timeline area says "No timeline kept for
this flight" and the trend still shows.

### 11. Live

As the wireframe: a two-by-two grid of tiles, each about 340 x 118 px, values in the largest font.

| Tile | Position | Value | Also on the tile |
| --- | --- | --- | --- |
| Cylinder 1 | top left | live temperature | "Alarm limit 375°" |
| Cylinder 2 | top right | live temperature | "Alarm limit 375°" |
| RPM | bottom left | live RPM | To the right of the live number: "Usual run-up" over the usual ground run-up range in the standard font ("Learning 3 of 5" until five run-ups exist). Nothing about the in-air figure: this is a ground screen and the pilot never looks at it in flight. Decided 2026-11-17 after the first field test. |
| Voltage | bottom right | live voltage, green at 7.6 V and above, yellow from 7.4 V, red below | "Alarm limit 7.2 V" |

With one cylinder the top row has only the cylinder tile. A sensor with no data shows a dash in
grey instead of a value. There is nothing to select on this view, but it is not a dead end:
Return, Enter or a tap anywhere leaves it and shows the previous view until the live switch is
turned off and on again. The wireframe has no link numbers on this screen and none are added.

### 12. The post-flight pop-up

A standard Ethos dialog, opened from the widget's wakeup once the flight has ended and the sticks
have been still for 2 seconds. It opens only when there is something to say: at least one yellow
or red flag, or a limit reached. All-clear and learning flights stay silent and only update the
home mark.

- Title: "Flight 47: 3 changes".
- Message, as the wireframe: each change on two lines, the metric name then its numbers:
  "Cylinder 2 max temp" / "318°, usual 285°, up 33°". A limit that fired is one more entry:
  "Low voltage limit" / "reached, 7.1 V". Three changes fit; from the fourth on, the last entry
  reads "and 2 more, see Show details".
- Buttons (wording decided 2026-11-16): **Keep watching**, **New normal**, **Show details**. The
  names say what happens to the plane's usual values, not what happens to the box. Keep watching
  is the highlighted default: it leaves the range alone, so a change that is still there next
  flight is flagged again. New normal writes an adopt row for every listed change. Show details
  opens the Report, as the requirements text says, with every changed row marked.
- Two help lines end the message, so the choice explains itself at the field:
  "Keep watching: warn again if it repeats next flight." and "New normal: treat these values as
  usual from now on." With three changes listed the dialog still fits.
- After New normal, the Report shows "Adopted" in grey for those metrics instead of "Up 15°", so
  the button's effect is visible the next time the report is opened.
- One vibration pattern and one tone when it opens. Nothing spoken.
- The dialog does not close on a tap outside it, so a stray touch cannot dismiss it unseen.
- Showing it writes the "shown" row; closing it writes nothing more except the adopt row for
  New normal.

**Two things the wireframe draws that an Ethos dialog cannot:**

- *Colour squares and bold names inside the message.* The dialog message is plain text in one
  style. The Report, one button away, has the colours. Ethos does let a dialog paint over itself,
  which the probe exercised, but the dialog's inner layout is not documented, so painting squares
  into it is left for a later version if the text alone proves too flat.
- *Dialog width.* The wireframe's dialog is 440 px wide. Ethos takes a width request; the official
  example uses 500. Wingman asks for 540 so the two-line entries and the three button labels never
  wrap.

### 13. Settings

As the wireframe, below the counter's rows, which stay exactly as they are:

| Row | Control | Default | Notes |
| --- | --- | --- | --- |
| Wingman assistant | On / Off | **Off** | Off is plain Flight Counter: every Wingman row below is hidden, no limits, no live screen, no mark. On reveals the rows and enables the assistant |
| Ignition switch (ends the flight) | switch-position picker | Not set | the position that kills the engine, for example SF↑ |
| Live screen switch | switch-position picker | Not set | |
| Temperature limit | number | 375°F, or 190°C when the cylinder sensor reports Celsius | unit shown after the number |
| Voltage limit | number with one decimal | 7.2 V | |
| Sensors | button: Find sensors | | repeats the pre-fill for rows that are Not set; rows with a sensor are left alone |
| Cylinder 1 temp | On/Off, sensor picker, live value | On, pre-filled | |
| Cylinder 2 temp | On/Off, sensor picker, live value | On, pre-filled | Off means a single-cylinder engine: no second row, no spread |
| RPM, ground and air | On/Off, sensor picker, live value | On, pre-filled | one sensor feeds both RPM metrics |
| Voltage sag | On/Off, sensor picker, live value | On, pre-filled | the same sensor feeds the voltage limit |
| VFR 2.4G, VFR 900M | On/Off, sensor picker, live value | On, pre-filled | |
| RSSI 2.4G, RSSI 900M | On/Off, sensor picker, live value | On, pre-filled | |
| note | text | | "Changing a sensor restarts that metric's history" |

There is no separate "Cylinders" row; the wireframe handles one cylinder by switching Cylinder 2
off, and so does Wingman.

The wireframe shows the live value in parentheses inside the picker, "Temp1 (72°)". An Ethos
sensor picker shows only the sensor's name, so each metric row has three slots on one line: the
On/Off, the picker, and a text slot with the current value, updated twice a second while the form
is open, as the probe did. A row whose sensor is not set shows "Not set" in that slot and its
metric is off. A sensor that exists but currently has no data still pre-fills and shows a dash.

Pre-fill tries the Ethos default names first and then the names seen on this radio: for RPM "RPM"
then "ENGINE RPM"; for temperatures "Temp1" and "Temp2" then "LEFT TEMP" and "RIGHT TEMP"; voltage
"RxBatt"; the four link sensors by their exact Ethos names "VFR 2.4G", "VFR 900M", "RSSI 2.4G",
"RSSI 900M". A single-band receiver has no 900M sensors, so those rows show Not set and stay off.

Settings are saved and shared across Wingman widgets on the model the way the counter's are: each
widget keeps a stamped copy and the newest wins at power-up.

### 14. Decisions taken (2026-11-16)

1. **Find sensors.** Decided 2026-11-16: fills only the rows that are Not set. A sensor picked by
   hand is left alone.

2. **Entering the Report from Home.** Decided 2026-11-16: only a tap on the result mark, or Enter
   while the widget has focus. A tap elsewhere on the home widget does nothing.
   Revised 2026-11-23 after the field: the bare mark did not read as something you could press.
   The mark is now part of a real **Flight report** button at the top right of the home screen
   (a tile with the coloured square, the result words and "Flight report"; a 2 px accent frame
   while the widget has focus). Enter or a tap on the button opens the Report. And after every
   closed flight, change or no change, every widget switches to the Report by itself; the pop-up,
   if any, opens over it, and Return goes back to the counter.

3. **The "Usual" column.** Decided 2026-11-16: show the range, "270–303". "Up 15°" is measured
   from the edge of that range. A Normal row shows the range too.

### 15. Assumptions made in this part

- The Report shows every tracked metric, flagged or not; the pop-up lists only the changes.
- The Detail view opens from any Report row, not only flagged ones.
- "First flight outside the usual range" means the previous three flights sat inside the range;
  "Moving this way for 3 flights" means they moved steadily toward the new value.
- Small and tiny slots show no result mark at all.
- The pop-up's Show details button opens the Report (as the requirements text says), not the
  Detail view; the Detail is one more Enter from there.

---

## Part 3: the edge-case pass

Every case the requirements doc lists already has a rule. This part checks that each rule has a
home in parts 1 and 2, adds the cases the build itself creates, fixes every number's reference
point, and says how each piece is tested before it reaches the radio.

### 16. Cases from the requirements, and where each one lives

| Case | Rule (from the requirements) | Where it lives |
| --- | --- | --- |
| Engine run on the ground, trigger never fires | Not a flight. Limits still work | Ground state goes back to Idle; the trace file is reused next time, nothing written to the flight log |
| Ground run before the flight | Run-up of 3 s or more is attached to the flight | Ground state; the run-up value is carried into the flight row |
| Second flight without a power cycle | Not counted, so not tracked. Limits still work | Closed state ignores the engine; limits read sensors in every state |
| One count per power cycle switched off | Each count starts a flight, ending at the next kill | Closed goes back to Idle when the counter's latch releases instead of waiting for power-up |
| No ignition switch set | Tracking and pop-up off, status line says so | Flight state ends only by the 10-second rule, result "Not compared"; section 8 status line |
| Ignition killed in the air, dead-stick landing | Flight ends there; pop-up waits for still sticks | Ended state; the 2-second still rule with its deadband |
| Engine stops in flight, ignition on | Stopped after 3 s of zero RPM; temp and RPM sampling stop; the report notes it | Sampler freezes temp and RPM at the stop; flight row carries an "engine stopped at m:ss" flag shown in the Report's left panel |
| Plane powered off before the kill switch | 10 s without telemetry ends the flight | Flight state, telemetry-current flag |
| Radio off, model changed or crash before kill | Closed at next start, incomplete, out of history | Boot-time check in section 4 |
| Trigger switch already on at power-up | Unchanged from the counter | The counter owns it |
| Telemetry dropout in flight | Samples ignored during and 2 s after; counted for the link metric | Sampler; dropout count in the flight row |
| Zero or implausible readings | Voltage under 3.7 V and odd temperatures ignored | Sampler, limits and summary all read through one plausibility filter (section 18) |
| Sensor sends nothing all flight | Yellow, "No data" | Summary; Report status; pop-up entry |
| Single-sample spike | Typical values and 3-second holds | Medians for RPM; per-wakeup hold timers for limits |
| Sensor reports Celsius | Values and defaults follow the unit | Unit read from the sensor at pre-fill and at every summary |
| Sensor changed in settings | That metric's history restarts | `sensor` row in the flight log; range counts only rows after it |
| Widget added before sensors discovered | Find sensors repeats the pre-fill | Settings; fills Not set rows only |
| No RPM sensor | Engine running falls back to the switch, then to flight-in-progress | Section 2 fallback chain, evaluated on every wakeup |
| Single-cylinder engine | No second row, no spread | Cylinder 2 switched off in settings |
| New plane, fewer than 5 flights | Grey, "Learning 3 of 5" | History; learning counted per metric from its last `sensor` row |
| Slow seasonal drift | Absorbed by the rolling 10 flights | Range recomputed from the last 10 complete flights every time |
| Two props alternating | Each switch flagged; adopt makes it usual | Flagged values stay out of the range until adopted or flagged 3 in a row |
| Model renamed or copied | Follows the counter's record | Same `M<n>` key; a copy gets a new key and empty history |
| Radio clock wrong | Ordered by position in the log | Rows are read in file order; timestamps are labels only |
| IMAC practice | Flagged like any change | No special case |
| Several metrics changed | One pop-up lists all; New normal covers all | Section 12 |
| Pop-up ignored or radio off with it showing | Counts as Keep watching | Decision 2 in part 1; the home mark keeps the result |
| Pilot in a menu when the flight ends | Pop-up still appears | Proven on the radio from the widget's wakeup |
| Limit while Ethos is speaking | Value queues behind | Proven: three numbers queued in order on the radio |
| Radio muted | Limit still shows on Live and in the Report | "Limit reached" status; Live tile value turns red while the limit holds |
| Detail for a flight older than 5 | Trend only | Section 10 |
| SD write fails | Keep running, retry each second, say so | Section 4 queue; status line |
| Smaller slot | Counter layouts plus a mark | Section 8 |
| Two Wingman widgets | One shared state | Module-level state, as the counter |
| Time resolution | Whole seconds unless the probe finds better | Probe found 1 ms; all holds use the millisecond clock |

### 17. Cases the build adds

These come from the probe findings and the design choices, not from the requirements.

| Case | Rule |
| --- | --- |
| Ethos calls the widget's save hook on every settings change, not only on close | The hook only stores settings and flushes the write queue. Nothing heavy, nothing that assumes the form is closing. A sensor change takes effect at once and writes its `sensor` row once, when the picked sensor actually differs from the stored one |
| Settings form open while a flight is running | Sampling, limits and the state machine continue; they never depended on the screen. The pop-up is not opened while the settings form is known to be open (from the configure call until the next paint of a home view); it waits |
| A dialog is already on screen when the pop-up is due | Wingman does not stack dialogs. If its own pop-up is open nothing new is opened; the flight is already written, and the home mark carries the result. Whether Ethos lets a Lua dialog open over a system dialog is unknown and is checked in the simulator during the build |
| Ignition kill position already active when the engine starts | Normal: many pilots arm the kill until the engine is primed. The flight ends on the first change to the kill position after the counter has counted, not on the position being active |
| Kill switch flipped during Ground, before the count | Treated as an engine stop, not a flight end. Ground goes back to Idle, keeping the buffer |
| Counter trigger delay | The counter decides when a flight counts. Wingman reads its state; the Ground state covers the delay |
| Counter's Undo last flight | The Wingman flight row keeps its own timestamp and stays in history; the counter's number shown in the Report is the number at the time of the flight and is not renumbered |
| Counter's Erase this model's flights | Also wipes the Wingman flight log and traces for the model; it restarts in learning (decision 1, section 20) |
| Model changed mid-flight | The flight is closed as incomplete under the old model key before the counter rebinds; the counter's 3-second settle gives time for that write |
| Assistant switched Off, later On | Off abandons any flight as incomplete and stops sampling. On resumes from Idle; history is untouched. A pilot who never switches it On has Flight Counter 2 behaviour with a new name |
| Both limits active at once | Spoken values alternate every 5 s, temperature first. Each limit keeps its own 3-second hold and its own repeat timer |
| A limit recovers and fails again | The 3-second hold must be met again before it speaks again; the hold is the hysteresis |
| Temperature limit with one cylinder missing data | Judged on the cylinders that have data. With neither, the limit stays silent and both rows show No data after the flight |
| Voltage sag with dropouts | The 20-second window around the low only uses samples that were current; fewer than 5 usable samples means no sag value, shown grey |
| Full throttle during a dropout | Time at full throttle still counts for the 10-second qualifier, but RPM readings during the dropout and the 2 s after are not used for the typical value |
| Run-up longer than the buffer | Only readings after the first second count, so a 20-second hold is 19 seconds of readings; the longest hold before the count wins |
| Trace write slow on the radio (10 to 14 ms) | One append per 2-second window, never two; if a window is missed because a wakeup was late, the next row carries the real elapsed time, so the timeline stays honest |
| Detail view for the flight in progress or just ended | Reads from memory, not from the file |
| Detail view for an older flight | Reads its trace file in chunks across wakeups and shows "Loading…" until done; never in a paint |
| Paint budget on the Detail | 150 line segments, 12 bars, text. Measured 64 ms for 360 segments on the radio, so about 30 ms here, at 2 paints a second |
| Widget key events arrive only with focus | Touch always works; wheel and keys only once the widget has focus, which Ethos gives when the pilot scrolls to it. The frame on the result mark shows when that is the case |
| Two Wingman widgets, one presses New normal | The adopt row is written once; both widgets see the shared state change |
| Wingman on a model that never had the counter | The counter creates its record as today; Wingman starts in learning |
| Flight log row longer than expected | Rows are written as one line; a half-written last line (power cut during a write) is skipped when the file is read, and a diag row notes it |

### 18. Numbers and their reference points

Every constant in one place, with what zero means.

| Number | Value | Reference |
| --- | --- | --- |
| Wakeups per second on the radio | about 22 | measured; nothing depends on the exact rate |
| Sample window | 2 s | from the millisecond clock |
| Engine running | RPM above 1,000 for 2 s | RPM in revolutions per minute as the sensor reports |
| Engine stopped | RPM reads 0 for 3 s | a reading of exactly zero; "no data" is not zero and does not stop the engine |
| Telemetry lost for good | 10 s | since the telemetry-current flag went false |
| Dropout settling | 2 s | after the flag goes true again |
| Throttle full | 95 % of travel | stick value 973 or more on the -1024 to +1024 scale the probe read |
| Full-throttle qualifier | 10 s total | summed over the flight, per wakeup |
| Run-up | full throttle held 4 s or more on the ground, ended 10 s or more before the trigger | per wakeup; median of the last 2 s of readings |
| Sticks still | 2 s | no wakeup in that time with more than 20 units of change on any of the four sticks |
| Pop-up delay cap | none | the pop-up waits as long as the sticks move; see decision 2 in part 1 for what happens if the radio goes off first |
| Voltage ignored below | 3.7 V | as read |
| Temperature plausible | 0 to 600 °F, or -20 to 320 °C by the sensor's unit | readings outside are treated as no data for that sample |
| Voltage sag window | 20 s around the low | the low is the worst reading of its 2-second window; the reference is the median of the mean voltage of the 5 windows before and 5 after; sag = reference minus the low. (The earlier Python analysis used the whole flight's median instead, so its sag figures run about 0.05 V higher than Wingman's; the yellow and red steps were kept.) |
| Spread | hottest cylinder max minus coolest cylinder max | over the flight |
| High temperature limit | 375 °F or 190 °C, held 3 s | engine running by the fallback chain |
| Low voltage limit | 7.2 V, held 3 s | telemetry current |
| Limit repeat | every 5 s | per limit, alternating when both are active |
| Live voltage colours | green at 7.6 V and above, yellow from 7.4 V, red below | as read |
| Usual range | last 10 complete flights with a value | after the metric's last `sensor` row, flagged values excluded as in section 4 |
| Learning | fewer than 5 such flights | per metric |
| Auto-adopt | flagged 3 flights in a row | same direction, same metric |
| Traces kept | last 5 flights | per model, round-robin files |
| Timeline segments | 150 at most | every n-th sample |
| Trend | last 12 flights | complete ones |
| Yellow and red steps | as in the handoff table | measured from the edge of the usual range |

### 19. How it is tested before the radio

The simulator has no telemetry and the radio has no plane until the field, so most of the logic
is proven on the Mac first.

1. **Replay harness, on the Mac.** The 94 Skywing logs on the SD card drive the flight tracker,
   sampler and history through a fake Ethos, one log after another, as the counter's own harness
   drives its core. It checks the state transitions, every metric value against the Python
   analysis already done, the usual range after each flight, which flights pop up (about 15 of 88
   expected), the adopt and auto-adopt rules, the incomplete-flight recovery, and that no wakeup
   or paint exceeds the instruction budget. This is where the numbers in section 18 are tuned.
2. **Simulator, X20RS 1.6.8.** Screens, navigation, settings form, dialogs. Live values come from
   a replay mode that feeds a log through the widget inside the simulator, so the Report, Detail
   and Live views show real shapes. Screenshots from a macro are compared with the wireframes
   before anything is shown to Gihad.
3. **Radio, no plane.** Speech alternation, vibration, the pop-up over a menu, the result mark,
   settings pre-fill against the real sensor names, a power-off in each state.
4. **Field.** First flights run with Wingman in learning. The probe's remaining question, live
   sensor values and rates, is answered by the first flight's trace.

### 20. Decisions taken (2026-11-16)

0. **Identity.** Wingman is Flight Counter version 3: same repo, key and data folder, displayed
   name "Wingman", install folder renamed to `Wingman`, version 3.0.0, assistant off by default. This replaces the handoff's "features
   are on by default".

1. **Erase in the counter** also wipes the Wingman flight log and the five trace files for that
   model. The plane starts over completely, in learning. The erase is done the counter's way: the
   files are removed and a diag row notes it; a removal that fails is retried every second like
   any other write.

### 21. Assumptions made in this part

- The pop-up waits while the settings form is open and shows once it closes.
- The Report notes an in-flight engine stop in its left panel; it is not a metric row.
- An erased or half-written last line in a data file is skipped, not treated as an error state.
- Temperatures outside 0 to 600 °F are implausible for this use.
