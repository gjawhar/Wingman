# Findings for Gihad

Design's findings from redrawing 3.1.0. They are findings, not changes, and nothing here is in the design system or the redraws. **Their status lives in product management's decision queue** (sent 2026-12-21, each tagged with what it blocks); this page only keeps the ids so the rest of the system can point at them.

| # | Finding (one line) | Blocks |
| --- | --- | --- |
| F1 | Handoff PNGs 1, 2, 3, 5 predate final 3.1.0 wording; the code renders are the reference | Nothing (reference choice made) |
| F2 | Detail and live keep 784x294 layout at 800x480, bottom 186 px empty | Detail/live mockups if PM proposes a change |
| F3 | Detail reading line cut at 280 px ("usua..") | Copy sign-off of W-14 strings |
| F4 | Pop-up change line: code "297°, usual 268 to 276, up 21" vs docs "318°, usual 285°, up 33°" | Copy sign-off of W-15 |
| F5 | Report table shows "Learning 3/5" vs approved "Learning 3 of 5" | Copy sign-off of W-09, W-12 |
| F6 | Short vs full metric names at 784x294 depend on real font widths | Snapshot sign-off of W-11 (needs simulator) |
| F7 | Last-flight panel on the counter page is dead code in 3.1.0 | Build (drop it) |
| F8 | Light theme: yellow text 2.9:1, green 3.5:1 on white | Nothing now; a possible proposal after a field look |
| F9 | Plane health full page (brief v2) vs today's small-slot counter with result word | Plane health slot list (S-08, W-11) |
| F10 | Fonts measured only on X20RS 1.6.7 (QA: FONT_STD is 26 px on 26.2.1); slot sizes partly estimates | Slot-size matrix; render-snapshot tolerances |
| F11 | Pop-up redraw approximates Ethos's dialog | Pop-up snapshot reference (QA to capture) |
