# In-app About (proposal, needs Gihad's approval)

Today (3.1.0) the last settings row is the Version row: label "Version", a focusable button "Wingman 3.1.0"
(it must stay focusable so the page can scroll to it). The template keeps that row and, only if approved,
adds two rows above it. All widths checked with tools/copy_width.py (settings form font).

| Row label | Value | Width (px / room) | Status |
|---|---|---|---|
| About | (section header) | 60 / 370 | Proposal |
| Flight data | scripts/FlightCountData | 241 / 350 | Proposal |
| Help and updates | github.com/gjawhar/FlightCount | 329 / 350, tight | Proposal |
| Version | {App name} {x.y.z}, e.g. "Wingman 4.0.0", "Flight Count 4.0.0" | 178 / 350 | Keep (today's row) |

Description line (README top, FrSky Suite, release title), proposal:
- Wingman: "Wingman: your gas plane's health" (from product management's brief v2)
- Flight Count: "Flight Count: every flight, counted"

Rules: no marketing words; the version always matches core.VERSION; the folder line names the data folder so a pilot knows what never to delete.
