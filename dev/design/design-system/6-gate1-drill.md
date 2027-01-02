# Gate 1 drill: counter page, idle

The first run of the gate-1 SOP on a real screen (the team's gate drill, led by product management). Use cases: S-06 (see my flight counts), S-08 (fit every slot size), S-09 (follow the radio's theme). All Keep, so the mockup must equal 3.1.0.

**Mockup:** the counter page drawn by `EthosDS.screens.counter` with fixture `idle` (Extra 330SC, Today 3, Lifetime 143, Sep 12, 2026 137, trigger SF down, 5 s delay), from the mockup template. Preview: *Gate1DrillCounterIdle* (each picture: 3.1.0 render, mockup, differences in magenta).

**Result: no differences.** Pixel comparison of the 3.1.0 render (real paint code, render harness) and the mockup, both drawn at 1x in the same browser:

| Slot | Theme | Pixels that differ | Where |
| --- | --- | --- | --- |
| 784x294 | dark | 0.04% | glyph edges only (anti-aliasing of "AM", "Extra 330SC") |
| 784x294 | light | 0.05% | glyph edges only |
| 800x480 | dark | 0.02% | glyph edges only |
| 800x480 | light | 0.03% | glyph edges only |

**Mockup checklist**

- [x] Tokens only (palette, fonts, radii, spacing from this system)
- [x] Every status colour has its word (Today's green is a number with its TODAY label; the green bar is this month, labelled S and 12)
- [x] Fits at 784x294 and 800x480, both themes (smaller slots: Flight Count small slots preview, also equal to 3.1.0)
- [x] Numbers use their size lists (Today xxl, others lb) and fit
- [x] Worst-case strings: model name cut at 290 px with ".." as 3.1.0 (not exercised by this fixture; the long-name fixture is a follow-up for QA's worst-case dataset)
- [x] States: idle here; counting, logged, unreadable, install day in the Flight Count previews, all equal to 3.1.0
- [x] Focus: none on this page (the wheel is left to Ethos)
- [x] Input: no actions on this page; Return, wheel and Enter go to Ethos
- [x] Paint budget: no circles; text draws as 3.1.0 (QA reports the instruction count)
- [x] Nothing moved

**Time:** about 20 minutes from start to evidence, inside the SOP's same-session target for a Keep screen.

**Gate 1 decision for Gihad:** approve "counter page, idle: same as 3.1.0" (no change to review).

## Drill 2: Plane health Report home, 800x480, night (gate 1, 2026-12-21)

Keep screen. Worst-case data from PM's gate 0: two cylinders, both bands, every row, a red (RSSI 2.4G "Down 12") and two yellow flags, "Learning 3/5", "Not enough data" on full-throttle RPM, 4-digit lifetime (1180), °F.

![3.1.0 render, mockup, difference](/_blob/800be39d385beb535db60b344ce58275)

- 3.1.0 side: the real 3.1.0 paint code, rendered by the harness with a new worst-case shot (drill2_fs_report_worst_night, added to render-extra-shots.lua).
- Pixel difference: 0.065% of the screen. All of it is glyph anti-aliasing; the largest cluster is "AM" in "Landed 10:20 AM", about 1 px of sub-pixel text placement. **No differences.**
- What the worst case shows (3.1.0 behaviour, kept): with "Not enough data" in the status column, every metric drops to its short name ("Cyl 1 max temp", "Full-thr RPM"). That choice uses harness width estimates; real Ethos 26.2.1 widths are about 25% narrower (F6), so the simulator may show full names. QA confirms at gate 5.
- The model name is not on this screen (Ethos shows it in its title bar), so "CARF EXTRA 330 SC 2" needs no fit check here.

Checklist (scope: 800x480 night only, as PM set):
- [x] Tokens only (render and mockup use the same palette)
- [x] Every status colour has its word
- [x] Fits at 800x480 night (other sizes and day not in this drill)
- [x] Numbers fit: 1180 at XXL in the band, 1180 at L in the count tile
- [x] Worst-case strings fit or are shortened the 3.1.0 way (short names)
- [x] States in scope drawn: learning row, no-data row, red and yellow flags
- [x] Focus states: unchanged from 3.1.0 (drawn in the Report previews); wheel order rows 1-10 then the count tile
- [x] Actions: tap a row opens its detail, tap the count tile opens counts, Return on home is Ethos's (unchanged)
- [x] Paint budget: no circles, no plots on this screen; ~5k app instructions at 800x480 (3.1.0 smoke harness)
- [x] Nothing moved
