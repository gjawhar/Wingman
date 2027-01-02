# Flight Counter 2: what the code does today

A factual description of `FlightCount2/` at version **2.0.1** (commit 76e5cec). It covers only what the code does. Anything the code itself doesn't settle is marked **Unclear**.

Source files (1,481 lines in total):

| File | Lines | Role |
|---|---|---|
| `main.lua` | 93 | Registers the widget and wraps every entry point in `pcall` |
| `core.lua` | 782 | Storage, model identity, totals, the counting rule, shared settings |
| `draw.lua` | 299 | Every `lcd.*` call: palette, fonts, text, rounded shapes, tiles, chart |
| `screen.lua` | 220 | One paint function per slot size, plus the status-line logic |
| `config.lua` | 87 | The settings form, and applying Undo, Erase and "Flights before" on close |

---

## 1. Basics

**Target radio and Ethos version.**
- The code has no version or board check.
- Comments name the **X20RS** with fonts and slot sizes "measured on the X20RS 1.6.7 simulator" (`draw.lua:29`, `screen.lua:2`).
- A `config.lua` comment mentions a pilot using a **Twin X Lite** (2026-11-11).
- The README says Ethos 1.6 or 26: field-tested on an X20RS running Ethos 1.6, and in the FrSky Suite X20RS simulator on 1.6.7 and 26.1.2.
- APIs that may be missing are probed with `pcall` or an existence check, and the code falls back without them (see §7).

**Folder layout on the radio.**
```
scripts/
├── FlightCount2/          the widget (main.lua, core.lua, draw.lua, screen.lua, config.lua)
└── FlightCountData/       created by the widget at run time, never shipped
    ├── models.csv         model index
    ├── M<n>.csv           one append-only log per model (M1.csv, M2.csv, ...)
    ├── diag.csv           trouble log
    └── models.tmp         transient: written, then renamed over models.csv
```
- `main.lua` loads the other four files with `loadfile("core.lua")` and the like, using relative names.
- The data folder is located by trying `SCRIPTS:/FlightCountData/`, then `/scripts/FlightCountData/` (`core.lua:25`).
- The first of those that already holds `models.csv` wins. Otherwise the first one where `os.mkdir` plus a probe-file write succeeds is used (`core.lua:198-216`).

**Read-only v1 files.** Flight Counter 1.x data is read, never written:
- `SCRIPTS:/FlightCount/Files/` or `/scripts/FlightCount/Files/`
- Files named `<model name>-Lifetime.txt` and `<model name>-Preset.txt`.

**Installation (not in the Lua code).**
- `tools/make_zip.py` builds a FrSky Suite ZIP with `ethos_lua_manifest.json` at the root (key `flcnt20`, folder `FlightCount2`) next to the `FlightCount2/` folder.
- FrSky Suite's Lua installer writes it to `scripts/FlightCount2/`.
- Alternatively, copy the `FlightCount2` folder into `scripts/` by hand.
- The ZIP builder refuses to include any `.csv`, so a data file can never ship.

**Registered entry points** (`main.lua:78-91`): `system.registerWidget` with

| Field | Value |
|---|---|
| `key` | `"flcnt20"` |
| `name` | `"Flight Counter 2"` |
| `create`, `wakeup`, `paint`, `configure`, `read`, `write` | all registered, each `pcall`-wrapped |
| `persistent` | `true` |
| `title` | `false` (no Ethos title strip; the widget draws the model name itself) |

**Not registered:** `event`, `menu`, `build`, or any other callback.

---

## 2. Flight detection

**The rule** (`core.poll`, `core.lua:710-739`), run on every `wakeup`:

1. **No trigger switch set:** state is `noswitch` and nothing is counted.
2. **Switch state:** `active = cfg.switch:state() == true`. The call is wrapped in `pcall`, and an error counts as **off**.
3. **Switch off:** `seenOff = true`, the timer start is cleared, and the latch is released.
4. **Switch on, `seenOff` is true and not latched:**
   - If **One count per power cycle** is on and this model has already logged a flight this power-up: nothing happens (the timer stays cleared).
   - Otherwise a timer starts on the first "on" wakeup (`startAt = os.time()`). On each later wakeup, when `os.time() - startAt >= delay`, `logFlight` runs. If that succeeds, the counter latches.
5. **`logFlight`** (`core.lua:691-704`):
   - Needs a bound model.
   - **5-second dedupe:** if a flight was logged less than 5 s ago, it returns success without writing.
   - Otherwise it appends an `f` row, marks the model "counted this power-up", adds the flight in memory, and sets the "Flight N logged" pill for 5 s.
   - It writes the row even if the model's log couldn't be read. The pill's N is then empty.

**Details that follow from the code:**
- `seenOff` starts `false` at power-up **and after every model change** (`newCounter()`). A switch that is already on at power-up, or when a model loads, never counts until it has been seen off.
- After a count, the switch must go **off and on again** to count again. With One count per power cycle on, nothing more counts until the next power-up.
- **Timing uses `os.time()`**, which has 1-second resolution:
  - A delay of N s fires on the first wakeup where the elapsed whole-second difference reaches N. That is between N−1 and N seconds of real time, depending on where in the second the switch closed.
  - **Unclear:** how this behaves on the radio wasn't measured.
  - A delay of 0 counts on the first wakeup that sees the switch on.
- **"Counted this power-up" is an in-memory table** keyed by model (`S.countedThisPower`). It survives switching models within one session and is cleared only by Erase or by the Lua state restarting.
  - **Unclear:** whether anything other than power-up reloads the script on the radio.
- **One counter is shared** by all instances: the counter state is module-level, so every Flight Counter 2 widget on the model drives the same counter. The 5 s dedupe guards against two widgets writing the same activation.

**User-configurable parameters** (counting):

| Name (label) | Stored key | Type | Default | Range |
|---|---|---|---|---|
| Trigger switch | `switch` | switch source from `form.addSwitchField` (any switch, position, logic switch or function switch the picker offers) | none (`nil`) | picker |
| Trigger delay | `delay` | integer number field, suffix "s" | `0` | 0 to 1000 |
| One count per power cycle | `onePerCycle` | boolean | `true` | On / Off |

The other settings ("Flights before Flight Counter", Undo, Erase, Border) don't affect detection; see §4.

**Flight-end logic: none.**
- When the switch turns off, the latch resets so a later activation can count. Nothing is recorded at that moment.
- There is no flight duration, landing detection or end timestamp. A flight is a single timestamped row at the moment it was counted.

---

## 3. Screen

**Common to all layouts** (`screen.paint`, `screen.lua:208-218`):
- A full-widget background rectangle in `p.bg`.
- The layout chosen by size (see the table below).
- If **Border** is on, a 1-px `lcd.drawRectangle(0, 0, w, h)` frame in `p.grid`.

**Errors** (`main.lua:42-46`): any `pcall` failure is drawn on top:
- Text: `"Flight Counter error <where>: <message>"`, cut to 120 characters.
- Position (4, h−16), in `FONT_XS`, color `RGB(255,93,93)`.
- `lastError` is never cleared once set, so the message stays until the script reloads.

**Layout selection** (`screen.layout`):

| Layout | Condition (w × h in px) |
|---|---|
| full | w ≥ 600 and h ≥ 220 |
| wide | w ≥ 600 (any h) |
| half | w ≥ 300 and h ≥ 100 |
| small | w ≥ 170 and h ≥ 70 |
| tiny | everything else |

The comment at `screen.lua:2-3` cites full page 784×294, full-width half-height 784×132 and half page 388×132 on the X20RS 1.6.7 simulator.

**Unclear:** the comment doesn't say whether those sizes were measured with `title=false`. The thresholds above don't depend on the exact figures.

**Touch and keys:** none. No `event` handler is registered, and nothing in the code reads touch or key input.

### Fonts

`draw.font(name)` tries a list of global font constants in order (`rawget(_G, ...)`), taking the first that exists and that `lcd.font` accepts. It falls back to `FONT_S`.

| Code name | Tried in order |
|---|---|
| `xxl` | FONT_XXL, FONT_XL |
| `xl` | FONT_XL, FONT_L_BOLD |
| `lb` | FONT_L_BOLD, FONT_L, FONT_STD |
| `l` | FONT_L, FONT_STD |
| `b` | FONT_BOLD, FONT_STD |
| `std` | FONT_STD, FONT_S |
| `sb` | FONT_S_BOLD, FONT_S |
| `s` | FONT_S |
| `xsb` | FONT_XS_BOLD, FONT_XS, FONT_S |
| `xs` | FONT_XS, FONT_S |

**Numbers** (`draw.number`):
- Takes a list of sizes and uses the first whose text width fits `maxW` (the last size is used regardless).
- `nil` is drawn as `--`.
- `bold = true` draws the text twice, 1 px apart (faux bold).

**Labels** (`draw.label`): always uppercased, in `xs` and `p.sub`.

**Long text** (`draw.text(..., maxW)`): cut to fit, ending in `..`.

### Colors (`draw.palette`)

Dark is chosen when `lcd.darkMode()` returns true, or when that function is missing.

| Token | Dark | Light | Used for |
|---|---|---|---|
| bg | 27,31,38 | 255,255,255 | widget background |
| text | 242,244,248 | 20,24,32 | numbers, name |
| sub | 143,152,168 | 107,115,131 | labels, secondary text |
| dim | 79,88,104 | 185,192,204 | month letters before logging began |
| tile | 43,50,62 | 236,239,244 | tile fill, bar track |
| bar | 64,76,94 | 190,198,211 | chart bars |
| acc | 60,207,110 | 31,157,79 | Today number when > 0, current month, "logged" pill |
| accInk | 13,26,18 | 255,255,255 | text on the acc pill |
| warn | 240,160,44 | 217,130,11 | countdown, "no trigger", pending |
| bad | 255,93,93 | 214,58,58 | read error |
| grid | 58,66,80 | 210,216,225 | chart baseline, avg line, divider, border |
| info | 52,80,107 | 52,80,107 | v1 pre-fill note pill |
| infoInk | 232,241,255 | 255,255,255 | text on the info pill |

### Tile (`draw.tile`)

- A rounded rectangle, radius 8, in `p.tile`.
- An uppercase label at (x+10, y+6) in `xs` / `p.sub`.
- The number left-aligned at x+10, centered vertically between the label and the bottom. The bottom is 22 px up when there is a note, otherwise 6 px.
- An optional note at (x+10, y+h−20) in `xs` / `p.sub`.

### Status line (`screen.status` + `statusLine`)

One message, chosen in this priority order:

| Priority | Kind | Text (short form when it doesn't fit) | Drawn as |
|---|---|---|---|
| 1 | bad | "Can't read flight log - retrying" | text, `p.bad` |
| 2 | sub | "Loading..." | text, `p.sub` |
| 3 | warn | "No trigger switch - set one in widget settings" ("No trigger switch") | text, `p.warn` |
| 4 | counting | "Counting N s" | `p.warn` text, then a progress bar starting 12 px after it (8 px tall, at least 20 px wide, `p.warn` on `p.tile`) |
| 5 | just | "Flight N logged" | pill: `p.acc` fill, `p.accInk` text, font `sb`, drawn 3 px higher |
| 6 | note | "Pre-filled N from v1 - check in Settings" (shown 15 s) | pill: `p.info` / `p.infoInk`, font `xsb`, text fitted to w−24 |
| 7 | warn | "N flight(s) not saved yet - retrying" | text, `p.warn` |
| 8 | sub | "Counted - power-cycle to count again" ("Counted this power-up") | text, `p.sub` |
| 9 | idle | "Trigger <switch name> - N s delay" | text, `p.sub` |

The switch name comes from `cfg.switch:name()`. It falls back to "switch" if that fails, and "?" if no switch is set.

### Full page (`paintFull`)

| Element | Position / size | Font | Color | Content |
|---|---|---|---|---|
| Model name | (18, 6), max width 290 | lb | text | `model.name()` |
| Last flight | right edge at w−14, y 10 | s | sub | "Last flight today 3:42 PM", "Last flight 9/26/26 3:42 PM", "No flights logged yet", or empty while loading |
| Today tile | (18, 42), 128 × r1 | number: xxl → xl → lb, faux bold | acc if today > 0; text if 0; sub while loading | label "TODAY" |
| Lifetime tile | (156, 42), 156 × r1 | lb → b → std | text | label "LIFETIME", note "incl. N earlier" when Flights before > 0 |
| Month tile | (18, 42+r1+10), 128 × r2 | lb → b → std | text | label = this month's `os.date("%b")` uppercased, e.g. "SEP" |
| Year tile | (156, 42+r1+10), 156 × r2 | lb → b → std | text | label = the year, or "SINCE M/D" while the current year began before logging |
| Status line | (18, h−30), width 290 | s | see table | |
| Chart | (322, 42), (w−336) × (h−46) | | | only when the log is ready; options below |

- Tile rows: top 42, gap 10, bottom h−40.
- r1 = ⌊(h−92) × 0.55⌋ and r2 = (h−92) − r1. At h = 294 that is r1 = 111, r2 = 91.

### Chart (`draw.chart`)

**Overall frame.** The last 12 months, oldest first, one slot each.
- **Title** (full only): "FLIGHTS PER MONTH" label at the top; bars start 20 px lower.
- **Bars:**
  - Width max(4, ⌊slot × 0.66⌋), centered in the slot.
  - Height scaled to the 12-month peak, at least 3 px.
  - Rounded top with radius max(2, ⌊width/5⌋) and a square foot. Square if the bar is shorter than 3 × radius.
  - A month with 0 flights is a 2-px line.
  - Months before logging began draw no bar.
  - Colors: current month `p.acc`, others `p.bar`.
- **Baseline:** 2 px, `p.grid`.

**Labels:**
- **Values** (full, wide): the count above each bar in `xsb`. Current month in `p.acc`, others in `p.text`.
- **Month letters** (full, wide): J F M A M J J A S O N D in `xs` under the baseline. Current month `p.acc`, before logging `p.dim`, otherwise `p.sub`.
- **Range** (full): "Oct 2025" left and "Sep 2026" right in `xs` / `p.sub` at the bottom.

**Average line** (full): a dotted `p.grid` line plus "avg N" in `xs` / `p.sub`. Only shown when all 12 months are tracked and the bar area is taller than 40 px.

**Before logging began:**
- A dotted vertical start line in `p.sub` at the first tracked month.
- If Flights before > 0:
  - When the bar area is at least 60 px tall: "N earlier" in `b`, centered in the blank area. On full, "logging started M/D/YY" sits in `xs` below it. Each is drawn only if it fits.
  - Otherwise: "N earlier" in `xs`, right-aligned just left of the start line.
- If Flights before is 0: "logging started M/D/YY" next to the line (full only, bar area ≥ 60 px).

### Wide: full width, short (`paintWide`)

| Element | Position / size | Font | Content |
|---|---|---|---|
| Today tile | (8, 8), 124 × (h−16) | xxl → xl → lb, faux bold, Today color | "TODAY" |
| Lifetime label | (146, 10) | xs | "LIFETIME", or "LIFETIME, N EARLIER" |
| Lifetime number | (146, 28), max width 214 | lb → b | text color |
| Bottom line | (146, h−30), width 214 | | if the status kind is idle or sub: "Sep 3    2026 12" (month and year counts, `sb` / `p.sub`); otherwise the status line in `s` |
| Chart | (372, 6), (w−384) × (h−10) | | values, letters and "N earlier"; no title, range or avg |

There is **no model name** in this layout.

### Half page (`paintHalf`)

| Element | Position / size | Font | Content |
|---|---|---|---|
| Today tile | (8, 6), 132 × 90 | xxl → xl → lb, faux bold | "TODAY" |
| Model name | (152, 4), width w−160 | sb, `p.sub` | |
| Lifetime label | (152, 26) | xs | "LIFETIME" or "LIFETIME, N EARLIER" |
| Lifetime number | (152, 42), width w−162 | lb → b | |
| Month and year line | (152, 78), width w−160 | s, `p.sub` | "Sep 3    2026 12" (only when ready) |
| Bottom | (10, h−30), (w−20) × 26 | | when idle and ready: a mini chart (bars plus "N earlier", no letters or values); otherwise the status line in `s` at (10, h−28) |

### Small (`paintSmall`)

The width is split at ⌊0.45 w⌋.

| Element | Position | Font | Content |
|---|---|---|---|
| Today number | (10, 4), max split−16 | xxl → xl → lb, faux bold, Today color | |
| "TODAY" label | (12, h−24) | xs | |
| Divider | (split, 10), 1 × (h−20) | | `p.grid` |
| Lifetime number | (split+12, 16) | lb → b → std | |
| Right label | (split+12, h−24) | | "NO TRIGGER" (`xsb`, warn), "READ ERROR" (`xsb`, bad), otherwise "LIFETIME" |
| Bottom bar | (6, h−7), (w−12) × 5 | | the countdown progress in `p.warn`, or a full `p.acc` bar while "Flight N logged" is showing |

### Tiny (`paintTiny`)

The width is split at ⌊0.42 w⌋.
- "TODAY" label at (8, 2), with the number at (8, 16) in xl → lb → std, faux bold.
- "LIFETIME" label at (split, 2), with the number at (split, 18) in lb → std → s.
- During the countdown, a progress bar at (4, h−5), (w−8) × 4.
- No status text.

---

## 4. Settings (`config.build`, in order)

| # | Label | Control | Default / value |
|---|---|---|---|
| 1 | Same on every widget of this model | label only (`form.addLine`) | n/a |
| 2 | Counting | label only | n/a |
| 3 | Trigger switch | `form.addSwitchField` | none |
| 4 | Trigger delay | `form.addNumberField` 0–1000, suffix "s" | 0 |
| 5 | One count per power cycle | `form.addBooleanField` | On |
| 6 | Flights before Flight Counter | `form.addNumberField` 0–99999. **Only shown when the model's log is readable.** | the model's current value: 0, or the v1 pre-fill |
| 7 | Display | label only | n/a |
| 8 | Border | `form.addBooleanField` | Off |
| 9 | *model name* (or "This model") | `form.addStaticText` | "N flights" when readable, otherwise empty |
| 10a | Flight log | `form.addStaticText`. **Only when the log is unreadable** (replaces 10b–13). | "not readable yet (<reason or loading>)" |
| 10b | Undo last flight | `form.addChoiceField` "No" / "Undo flight N (M/D/YY h:mm AM)", or static text "no logged flights" | No |
| 11 | Erase this model's flights | `form.addChoiceField` "No" / "Erase all N flights" | No |
| 12 | Undo and Erase happen when you leave Settings | label only | n/a |
| 13 | Version | `form.addTextButton` "Flight Counter 2.0.1". The press handler does nothing. | n/a |

Row 13 is a text button rather than static text. A code comment explains that static text can't take focus, and an Ethos form only scrolls to follow focus. On a short screen (Twin X Lite) the last row couldn't be reached otherwise.

**Shared versus per-model values:**
- Rows 3, 4, 5 and 8 edit the model-wide shared table described in §5.
- Rows 6, 10b and 11 go into the widget's `pending` table and are only applied in `write()` (`config.apply`):
  - Erase wins and skips the rest.
  - Otherwise Undo runs, then "Flights before" is written if it changed.
  - `pending` is then cleared.

**Stale comment:** the header comment of `config.lua` still says the counting settings "belong to this widget". `core.lua` makes them per-model and shared (§5).

---

## 5. Storage

### Widget storage (Ethos `storage.write` / `storage.read`)

**Written** in `write()`. Each widget instance saves its own copy of the shared settings:

| Key | Contents |
|---|---|
| `switch` | the switch source |
| `delay` | number |
| `onePerCycle` | boolean |
| `border` | boolean |
| `cfgAt` | `os.time()` stamp of when this copy was saved |

**Unclear:** the code assumes Ethos calls `write()` when the settings page closes. It doesn't verify this.

**Read** in `read()`, passed to `core.adoptCfg`:
- A copy with no switch and no stamp (a never-configured widget) is ignored.
- Otherwise the copy with the **newest `cfgAt`** wins for the current model.

**Held in memory:**
- The live settings sit in `S.cfgByModel[<model file path>]`.
- They are shared by every Flight Counter 2 widget on that model.
- A rename moves the entry to the new path (`core.lua:512`).

### Files under `FlightCountData/`

**`models.csv`** is the model index and the only data file ever rewritten.
- **Columns:** `key,file,rxid,name,created,v1`, after a `#` comment header.
- **Values:**
  - `key`: `M1`, `M2`, ...
  - `file`: the `model.path()` string
  - `rxid`: the `model.id()` values joined with `|`
  - `name`: the model name
  - `created`: `YYYY-MM-DD`
  - `v1`: the model name whose v1 counts were claimed, or empty
- **How it's written:** to `models.tmp`, then `os.remove(models.csv)` and `os.rename`. Without a working rename, it falls back to a direct overwrite.
- **When:** a new model record, or any change to a record's file, name or rxid.

**`M<n>.csv`** is one append-only log per model.
- **Columns:** `ts,date,kind,n,extra`. `ts` is `os.time()`; `date` is `YYYY-MM-DD` local time.
- **Row kinds:**

| kind | n | extra | Written when | Meaning when parsed |
|---|---|---|---|---|
| `f` | 1 | | a flight is counted | one flight |
| `u` | −1 | date of the undone flight | Undo is applied | remove the most recent remaining flight |
| `b` | count | `v1` if pre-filled | v1 pre-fill on record creation, or "Flights before" changed in Settings | Flights before (latest wins) |
| `e` | 0 | | Erase is applied | discard every earlier row |
| `id` | 0 | `"<name> \| <path>"` | record created or updated | provenance; also sets the start date if none |

- **Totals:**
  - Lifetime = Flights before + the remaining `f` rows.
  - Today, month and year count `f` rows by their `date` text.
  - The start date comes from the first `id` or `f` row after the last `e`, or from the record's `created` date.

**`diag.csv`** is the trouble log.
- **Columns:** `ts,modelName,code,detail`.
- **Codes:** `boot`, `new_model`, `updated`, `refiled`, `renamed`, `model`, `append_fail`, `saved_late`, `load_retry_ok`, `before`, `undo`, `erase`.
- **Trimming:** when more than 350 rows have been written in **one power-up**, the file is rewritten as its last 300 rows.
  - The counter starts at zero on every boot, so as written the file can grow past 300 rows across power-ups.

### Failure handling

- A log that exists but can't be fully read is an **error state**: the screen shows dashes and "Can't read flight log - retrying". Counts are never shown as zero.
  - "Fully read" is checked by comparing the read length with `os.stat().size` when available.
- **Failed appends** go into an in-memory queue (`S.pending`). It is retried every second.
  - The queue is lost if the radio powers off before a retry succeeds.
- All recovery is retried once a second by `core.service`: folder, index, binding, log, queue.

### How a count is keyed to a model

- Each model record has a `key` (M1, M2, ...). Records are matched by the **model file path** from `model.path()`.
- The receiver ID is stored but **never used to match**.

**At startup or when a model loads (`bind`):**
- A record with the same file path is used, and its name and rxid are refreshed if they changed.
- Otherwise, if exactly one record has the **same name** and its file **no longer exists** in the models folder, that record is adopted under the new path ("refiled").
  - Two or more such candidates means no adoption: the code never guesses.
  - The models folder is found by checking for the path under `/models/`, `RADIO:/models/`, `SD:/models/`, `/`, `RADIO:/` and `SD:/`.
- Otherwise a **new record** is created with a zero count.

### Rename, copy and switch

**Renamed on the radio while the widget runs** (`checkModel`, every wakeup):
- **Same path, different name:** the record's name is updated ("renamed").
- **Path changed, old file gone, new path unknown:** treated as a rename. The record follows the new path and the in-memory settings move with it. A code comment states that Ethos renames the model file when the model is renamed.

**Path changed otherwise:**
- If the new path is unknown, the code waits **3 seconds** (`SETTLE_SEC`) in case the old file is still disappearing.
- Then it treats it as a **different model**: it rebinds, resets the counter and logs a `model` diag row.

**Renamed while the widget wasn't running:** caught at the next start only if the name still matches the orphaned record. Otherwise the model gets a new, empty record.

**Copied or cloned:**
- The copy has a new file path and the original file still exists, so it gets a **new record starting at zero**.
- The v1 pre-fill only applies to a model name not yet claimed in `models.csv`, so a copy can't claim the same v1 counts twice.
- **Settings for the copy:** keyed by its new path, so they start at defaults, unless its widgets' `read()` supplies saved values.
  - **Unclear:** whether Ethos copies widget storage along with a cloned model. That is Ethos behavior, not set by this code.

### v1 pre-fill

- When a record is first created, the code looks for v1 files under the model's **name**: `<name>-Lifetime.txt` and `<name>-Preset.txt`.
- If either exists and their sum is greater than 0, it writes a `b` row with that total, marked `v1`.
- It then shows a 15-second note: "Pre-filled N from v1 - check in Settings".

---

## 6. Telemetry and inputs

| Input | How it's looked up | Missing or failed |
|---|---|---|
| Trigger switch | picked by the user in `form.addSwitchField`; the source object is kept in settings and widget storage; read with `cfg.switch:state()` | not set: state `noswitch`, warning on screen, nothing counted. `state()` raising an error: treated as off. `name()` failing: shown as "switch" |
| Model file path | `model.path()` | `pcall`; `nil` or empty means binding fails ("no model path") and is retried every second |
| Model name | `model.name()` | `pcall`; falls back to "Model" |
| Receiver IDs | `model.id()`, joined with `|` | `pcall`; empty string if it fails or isn't a table |
| Clock | `os.time()`, `os.date()` | none |
| Theme | `lcd.darkMode()` | missing or erroring means dark |

**No telemetry sensors are read.** There are no source lookups by name or ID beyond the switch picker.

---

## 7. Ethos and Lua API usage

| Group | Calls |
|---|---|
| **system** | `system.registerWidget` |
| **lcd** | `lcd.getWindowSize`, `lcd.invalidate`, `lcd.color`, `lcd.RGB`, `lcd.font`, `lcd.getTextSize`, `lcd.drawText`, `lcd.drawFilledRectangle`, `lcd.drawRectangle`, `lcd.drawFilledCircle`, `lcd.drawLine`, `lcd.pen`, `lcd.darkMode` |
| **lcd constants** | `FONT_XXL`, `FONT_XL`, `FONT_L_BOLD`, `FONT_L`, `FONT_BOLD`, `FONT_STD`, `FONT_S_BOLD`, `FONT_S`, `FONT_XS_BOLD`, `FONT_XS`, `DOTTED`, `SOLID` |
| **form** | `form.addLine`, `form.addSwitchField`, `form.addNumberField` (and `field:suffix("s")`), `form.addBooleanField`, `form.addChoiceField`, `form.addStaticText`, `form.addTextButton` |
| **model** | `model.path`, `model.name`, `model.id` |
| **switch source** | `source:state()`, `source:name()` |
| **storage** | `storage.read`, `storage.write` |
| **io** | `io.open` (modes `"r"`, `"a"`, `"w"`), `file:read(2048)`, `file:write`, `file:close` |
| **os** | `os.time`, `os.date`, `os.stat`, `os.mkdir`, `os.remove`, `os.rename` |
| **Lua base** | `loadfile`, `assert`, `pcall`, `rawget(_G, …)`, `tostring`, `tonumber`, `ipairs`, and the `string`, `table` and `math` libraries |

**Calls guarded so the code still runs without them:**
- `os.stat`, `os.mkdir`, `os.remove`, `os.rename`
- `lcd.darkMode`, `lcd.drawFilledCircle` (square corners without it)
- `lcd.pen`, `DOTTED` and `SOLID` (hand-drawn dashes without them)
- every `FONT_*` constant (fallback lists)
- `field:suffix`
- `model.*`

**Which calls are proven on hardware:**
- The code alone can't tell which guarded calls really ran on hardware and which fell back.
- Per the README, the whole widget was field-tested on an X20RS running Ethos 1.6, and run in the X20RS simulator on 1.6.7 and 26.1.2.
- The `draw.lua` comments record measured fonts on the 1.6.7 X20RS: XS 8×15, S 9×18, STD 12×25, L 14×27, XL 19×37, XXL 24×49 (width × height of "8"). Bold exists for XS, S, STD and L only.
- **Unclear:** whether `FONT_BOLD` exists. If not, `b` falls back to `FONT_STD`.

---

## 8. Background behavior

**Every `wakeup` call does:**
- `core.init()`: once per boot. It resolves the data folder and binds the model.
- `core.service()`: rate-limited to once a second. It retries the folder, flushes unsaved rows, rebinds or reloads the log if needed, and writes the boot diag row.
- `core.checkModel()`: string compares on every call; file checks only when the path changed.
- `core.poll()`: reads the switch and runs the counting rule.

**Repaints:** `lcd.invalidate()` is called at most when the clock second changes, or when the counter state, data version or readiness changes.

**Visibility:** nothing in the code checks whether the widget is on screen. If Ethos calls `wakeup`, the counting runs.

**Unclear from this code:**
- Whether Ethos calls `wakeup` for a widget on a screen that isn't currently showing.
- How often Ethos calls `wakeup`. The code sets no rate.

**Several widgets on one model:** each instance's `wakeup` runs the same shared work. The functions are idempotent, and the counter and data are module-level and shared.

---

## 9. Audio and haptics

**None.** No `playFile`, `playTone`, `playNumber`, `playHaptic` or other sound, speech or vibration calls.

---

## 10. Known limits and workarounds in the code

**Robustness:**
- **Every entry point is `pcall`-wrapped**, so an error shows as red text instead of stopping the counting (`main.lua`).
- **Whole-file reads are chunked** with `f:read(2048)` in a loop. They are checked against `os.stat().size` to catch short reads (`core.lua:79-105`). The code doesn't say why it avoids `read("*a")`.
- **An unreadable log is an error, never zero.** The header comment says v1 lost counts by treating a failed read as zero.
- **Append-only logs**, plus a temp-file-and-rename index with a direct-write fallback.
- **The data folder sits beside the script folder**, so installing or updating can't replace it.

**Paths and identity:**
- **Two spellings of each folder** (`SCRIPTS:/…` and `/scripts/…`), and six candidate models folders.
- **A 3-second settle** before deciding a changed model path means a different model, because the old file may still be disappearing during a rename.
- **5-second dedupe** for two widgets logging the same activation.
- **The switch must be seen off** after power-up or a model change before it can count.
- **Settings shared per model despite Ethos storing them per widget.** Every widget saves a timestamped copy, and the newest wins at power-up. The comment says a switch choice only survives a reboot through Ethos widget storage.

**Settings form:**
- **Undo, Erase and Flights before are deferred** to `write()`. Scrolling a number never writes a row per step, and Undo and Erase need two actions.
- **The Version row is a text button** so the form can scroll to the last row on short screens (Twin X Lite).

**Drawing:**
- **Fonts:** built-in Ethos fonts only, with fallback lists. Faux bold is drawn 1 px apart because XL and XXL have no bold.
- **Rounded corners use circles of radius r−1.** A radius-c circle draws 2c+1 px wide, so this keeps the corners from poking 1 px past the edges.
- **Dotted lines** use `lcd.pen(DOTTED)`, or hand-drawn dashes when pen styles are missing.
- **Text that doesn't fit** is cut with `..`. Some status messages have a shorter form.
- **`title = false`** removes the Ethos title strip; the widget draws its own name and background.
- **Repaints are throttled** to once a second or on a state change.
- **The chart's average line** only appears once all 12 months are tracked, so it doesn't collide with the start-line labels.
- **Layouts switch by pixel size thresholds** rather than by named slot.

---

## Full source: `FlightCount2/main.lua`

```lua
-- Flight Counter 2 -- counts flights from a switch or logic switch you choose,
-- keeps one line per flight, and shows today, lifetime and monthly history.
-- A separate install from v1 (new folder, new widget key); v1 is never
-- touched, only read once to pre-fill "flights before".
-- Every entry point is pcall-wrapped so a failure shows as text instead of
-- silently stopping the counting.

local core   = assert(loadfile("core.lua"))()
local draw   = assert(loadfile("draw.lua"))(core)
local screen = assert(loadfile("screen.lua"))(core, draw)
local config = assert(loadfile("config.lua"))(core, screen)

local lastError = nil

local function create()
  local ok, err = pcall(core.init)
  if not ok then lastError = "init: " .. tostring(err) end
  return { pending = {}, lastInvalidate = 0, lastState = nil }
end

local function wakeup(widget)
  local ok, err = pcall(function()
    core.init()
    core.service()
    core.checkModel()
    core.poll()
  end)
  if not ok then lastError = "wakeup: " .. tostring(err) end
  -- Repaint once a second, and at once when the state changes.
  local now = os.time()
  local key = tostring(core.counter().state) .. tostring(core.S.version) .. tostring(core.ready())
  if now ~= widget.lastInvalidate or key ~= widget.lastState then
    widget.lastInvalidate, widget.lastState = now, key
    lcd.invalidate()
  end
end

local function paint(widget)
  local w, h = lcd.getWindowSize()
  local ok, err = pcall(screen.paint, w, h, core.counter(), core.cfg())
  if not ok then lastError = "paint: " .. tostring(err) end
  if lastError then
    lcd.color(lcd.RGB(255, 93, 93))
    pcall(lcd.font, FONT_XS)
    lcd.drawText(4, h - 16, string.sub("Flight Counter error " .. lastError, 1, 120))
  end
end

local function configure(widget)
  local ok, err = pcall(config.build, widget)
  if not ok then lastError = "configure: " .. tostring(err) end
end

-- Settings are the model's, shared by every Flight Counter 2 widget on it
-- (core.cfg). Each widget still saves a copy through Ethos; the newest copy
-- found at power-up wins.
local function read(widget)
  pcall(core.adoptCfg, {
    switch = storage.read("switch"),
    delay = storage.read("delay"),
    onePerCycle = storage.read("onePerCycle"),
    border = storage.read("border"),
    at = storage.read("cfgAt"),
  })
end

local function write(widget)
  local cfg = core.stampCfg()
  storage.write("switch", cfg.switch)
  storage.write("delay", cfg.delay)
  storage.write("onePerCycle", cfg.onePerCycle)
  storage.write("border", cfg.border)
  storage.write("cfgAt", cfg.at)
  local ok, err = pcall(config.apply, widget)
  if not ok then lastError = "settings: " .. tostring(err) end
end

local function init()
  system.registerWidget({
    key = "flcnt20",
    name = "Flight Counter 2",
    create = create,
    wakeup = wakeup,
    paint = paint,
    configure = configure,
    read = read,
    write = write,
    persistent = true,
    title = false,          -- no Ethos title strip: the widget shows the model name itself
  })
end

return { init = init, core = core }   -- core exposed for the test harness only
```
