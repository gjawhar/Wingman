# Drill 2, gate 0 (PM): Report home at 800x480, night theme

Started 05:39:54 UTC when the reviewer's message arrived. Keep behaviour; no change.

## Use cases in scope
- W-10 See the last flight's report as home (criteria W-10.1-.4)
- W-11 Read the report at any layout: W-11.2 (slot 400 px or taller: facts band across the top, table full width in FONT_L), W-11.3, W-11.4, W-11.5 (paint under budget at 800x480)
- W-12 Read every row the same way (W-12.1-.5; table form "Learning 3/5", change word "Up 21" without unit)
- W-13.1 Today / Lifetime tile on the report
- S-09 Follow the radio's theme (night = dark palette)

Worst-case fixture for every gate: two cylinders, both bands, every row present, a red and a yellow flag, one "Learning 3/5" row, "Not enough data" on full-throttle RPM, 4-digit lifetime, longest model name "CARF EXTRA 330 SC 2", °F.

## Release scope rehearsal (templates/release-scope.md): Wingman 3.1.0 re-release
| Use case | Keep/Change/New | Criteria QA must check |
|---|---|---|
| W-10, W-11, W-12, W-13.1, S-09 | Keep | as listed above |

Not in this release: everything else (rehearsal only). Compatibility: upgrade from 3.1.0 data; key flcnt20; X20RS 1.6, X20 Pro 26.2.
Exit criteria: as in the template. **Stop before publishing: no push of a tag, no release, nothing on main.**
