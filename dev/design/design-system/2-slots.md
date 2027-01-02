# Slot-size matrix

Which layout a widget draws is chosen by its slot size alone, never by radio name. Rules from 3.1.0 (`screen.layout`, `reportLayout`).

| Layout | Rule | Counter draws | Plane health draws |
| --- | --- | --- | --- |
| Full page | width 600+ and height 220+ | name, last flight, four tiles, status line, 12-month chart | report home, count page, detail, live |
| Band (full screen) | full page and height 400+ | as full page, taller tiles and chart | report with facts in a top band, table full width in FONT_L |
| Full width, short | width 600+, height under 220 | Today tile, Lifetime, month and year, chart | as counter, plus result word at the right |
| Half page | width 300+ and height 100+ | Today tile, name, Lifetime, month and year, 12-month strip or status | as counter, plus result word top right |
| Small | width 170+ and height 70+ | Today and Lifetime, one-word errors, a progress bar | counter only, no result word (no room for a word) |
| Tiny | anything smaller | Today and Lifetime | counter only |

## Known slot sizes

| Radio | Screen | Ethos layout | Slot | Source |
| --- | --- | --- | --- | --- |
| X20RS, X20 Pro (X20 family) | 800x480 | Full screen | 800x480 | Ethos full-screen layout; Gihad's layout |
| X20RS | 800x480 | Standard, full page | 784x294 | measured, Ethos 1.6.7 simulator |
| X20RS | 800x480 | Standard, title hidden | 784x314 | render harness |
| X20RS | 800x480 | Full width, half height | 784x132 | measured, 1.6.7 |
| X20RS | 800x480 | Half page | 388x132 | measured, 1.6.7 |
| X20 family | 800x480 | Small, tiny cells | about 256x95, 190x56 | estimates, not measured |
| X18 family | 480x320 | Full page | about 472x260 | estimate (harness) |
| X14, others | | | not measured | QA measures with the Ethos simulator |

## Type scale per radio

| Radio / Ethos | Font heights | Status |
| --- | --- | --- |
| X20RS, Ethos 1.6.7 | XS 15, S 18, STD 25, L 27, XL 37, XXL 49 | measured (FCFonts probe) |
| X20RS, Ethos 26.2.1 | XS 15, XS_BOLD 16, S 18, S_BOLD 18, STD 26, BOLD 25, L 27, L_BOLD 27, XL 37, XXL 49 | measured by QA in the simulator (qa/sim/results/X20RS-26.2.1-measure.csv) |
| X20 Pro, Ethos 26.x | assumed as 26.2.1 X20RS | to measure (simulator, `lcd.getTextSize`) |
| X14 | taller than the simulator's (BEST_PRACTICES) | to measure |
| X18 | not measured | to measure |

**Ethos 26.2.1 notes (QA, simulator):** only STD differs from 1.6.7 (26 vs 25 px). FONT_XL_BOLD and FONT_XXL_BOLD do not exist on 26.2.1, which is why 3.1.0 draws XL/XXL "bold" twice, 1 px apart. Real widths: STD "Flights" 68 px, "0000" 56 px; XL "Flights" 93 px, "0000" 80 px. The render harness width estimate gives STD "Flights" about 87 px, so harness and mockup layouts overstate text width by roughly a quarter; short-vs-full name choices at 784x294 (finding F6) wait on simulator renders of the report.

Every mockup is checked at 784x294 and 800x480 in both themes. A screen meant for smaller slots is also checked at 784x132, 388x132 and the small estimate.
