# Ethos family design system

Version 1, 21 December 2026. The look and behaviour every screen in the Ethos gas family shares: **Flight Count** (the counter, any model, any slot) and **Plane health** (working name; today's Wingman assistant, full page). Version 1 is extracted exactly from Wingman 3.1.0's paint code (`draw.lua`, `screen.lua`, `wm_screens.lua`, FlightCount main at 76893ab), so nothing here changes what a pilot sees. Anything that would change a screen is listed under Findings, never folded in.

Owner: the design role. Signs off mockups before build (gate 1) and render snapshots after build.

## Principles

1. **Read at a glance, at arm's length, in sun.** Numbers big, words short, one message per line. The pilot looks for a second, between other things.
2. **A colour never stands alone.** Every status colour sits beside a word (the 11 px square, then the word). Colour adds speed; the word carries the meaning.
3. **Follow the radio.** Dark or light comes from the radio's theme (`lcd.darkMode()`); there is no day/night setting. Fonts are Ethos's built-in fonts only, no text as images.
4. **Nothing moves unless it means something.** Fixed row order, fixed positions. A row with no sensor is left out; the rest keep their order.
5. **Every screen answers the wheel, Enter, Return and touch.** No touch-only or key-only screen.
6. **Cheap to paint.** Ethos aborts a paint past its instruction budget. Rounded corners are stepped rectangles, never circles; at most 150 line segments in a plot; text measured once and cached.
7. **Safe over pretty.** An unreadable log shows dashes, never zero. A value with no data shows `--` in grey.

## Colour

Two palettes, picked by the radio theme. Tokens (exact 3.1.0 values) are in the Colors section; their usage notes give contrast on `bg` and `tile`.

| Role | Token | Used for |
| --- | --- | --- |
| Ground | `bg`, `tile` | Widget background; tiles, buttons, highlighted rows, usual-range band |
| Ink | `text`, `sub`, `dim` | Main text; labels, heads, usual ranges, grey words; months with no data |
| Status | `acc` (green), `warn` (yellow), `bad` (red), `sub` (grey) | Status squares and words, Today, focus, counting, errors |
| On colour | `acc-ink`, `info`, `info-ink` | Text on green buttons and pills; note pill |
| Lines | `grid`, `bar` | Hairlines and dotted lines; chart and trend bars |
| Frame | `screen` | Ethos's own screen around a slot, mockups only |

Status words and colours (always together): Normal (green), Up 33° / Down 140 (yellow or red by the step), Limit reached (red), Adopted (grey), No data (yellow), Learning 3 of 5 (grey), Incomplete (grey), Short run-up, No run-up, Not enough data (grey). Home result: All clear (green), N changes (yellow, red when any red flag or limit).

## Type

Ethos built-in fonts, heights measured on the X20RS simulator, Ethos 1.6.7. See Typography for each size's job.

| Key | Ethos font | Height | Digit width | Bold |
| --- | --- | --- | --- | --- |
| `xxl` | FONT_XXL | 49 | 24 | drawn twice, 1 px apart |
| `xl` | FONT_XL | 37 | 19 | drawn twice |
| `l` / `lb` | FONT_L / FONT_L_BOLD | 27 | 14 | yes |
| `std` / `b` | FONT_STD / FONT_BOLD | 25 | 12 | yes |
| `s` / `sb` | FONT_S / FONT_S_BOLD | 18 | 9 | yes |
| `xs` / `xsb` | FONT_XS / FONT_XS_BOLD | 15 / 16 | 8 | yes |

Rules: every number tries its list of sizes largest first and takes the first that fits (`{xxl, xl, lb}` for Today). Missing font names fall back down the list. Tile labels are `xs`, upper case, in `sub`. Measure with `lcd.getTextSize`, never assume widths: X14 fonts are taller than the simulator's, and Ethos 26 on the X20 Pro has not been measured yet (Findings).

## Spacing, radius, sizes

Margins 18 px (counter page, detail, live), 14 px (report), 8 px (small slots). Gap 10 px between tiles. Tile radius 8, buttons 6, highlighted row 4, pills half their height. Status square 11 px, then 6 px, then the word. Focus ring 2 px in `acc`. Full tables in Spacing, Radius and Size.

## Components

Tile, Count tile, Status line (with pill and countdown bar), Month chart, Status badge, Button, Flight report button, Live tile, Timeline, Trend strip, Dialog. Each has a guideline and a live preview drawn by the mockup renderer. The report table, the band and the panel are drawn in the screens (Plane health report home).

## Screens

Every 3.1.0 screen is redrawn from this system at **784x294** (standard layout) and **800x480** (Ethos full-screen layout), beside the render of the real 3.1.0 code from the repo's render harness, in both themes where a render exists. Groups: *Screens: Flight Count* and *Screens: Plane health*. The screen inventory, slot-size matrix, input rules, gate-1 playbook and findings are the sections after this one.

## The mockup renderer (how to draw a new screen)

`components/bundle.js` defines `window.EthosDS`: the tokens, the Ethos font table, a drawing context (`Draw`) whose calls mirror the Lua helpers (`text`, `textRight`, `number`, `round`, `rect`, `line`, `square`), the components, the 3.1.0 screens and their fixtures. A mockup is a function `(d, w, h) => { ... }` passed to `EthosDS.mount(el, w, h, fn)` or `EthosDS.compare(el, title, w, h, refs, fn, note)`. Widths use the render harness's per-font estimates so layout choices match the harness; set `EthosDS.metrics = "canvas"` to use browser font widths instead. Real radio widths come from the Ethos simulator (QA).

## Where things live

- This design system (the source of truth for tokens, components and mockups).
- `/mnt/project-files/team/design/`: the mockup template page, the renderer source, the gate-1 drill evidence.
- **3.1.0 reference renders: one copy, QA's** `qa/snapshots/wingman-3.1.0/` (checked by CI's snapshot step). The renders shown in this system's previews are uploads of those same files (byte-identical); the extra shots design needed (784x294 and 800x480 counter page, live screen, detail pages) are being added to QA's set so CI checks them too. Design keeps no second copy.
- The repo branch `prep/design`, folder `design/` (never main).
