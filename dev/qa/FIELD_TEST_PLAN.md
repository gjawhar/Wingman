# Field test plan

For every release of Flight Count or Plane health (Wingman). About 15 minutes at home, then a normal flying day.
QA fills in the app, version and the "new in this release" list before handing it over.

**App and version:** ____  **Radio and Ethos version:** ____  **Date:** ____

## At home, before installing (5 minutes)

1. Plug the radio in. Copy `scripts/Wingman` (and `scripts/FlightCount4` if present) to the Mac as a backup,
   named with today's date.
2. Copy `scripts/FlightCountData` to the Mac too. QA uses this copy for the upgrade check; it never goes on GitHub.
3. Write down, for one gas plane and one counter-only model: Today, Lifetime, this month. (A phone photo is fine.)

## Install (5 minutes)

4. FrSky Suite, "Install Lua scripts", pick the release ZIP. Or unzip and copy the app folder into `scripts/`.
5. Restart the radio.

## Before flying (5 minutes)

6. Each model you wrote down shows the same Today, Lifetime and month.
7. A gas plane's home screen shows the same last flight report as before; settings unchanged.
8. Open the widget settings once and scroll to the Version row: it shows the new version.
9. If this release adds Flight Count: place it on one counter-only model, pick the trigger, check the counts match.
10. Anything that says "error", "failed" or shows dashes instead of numbers: take a photo and stop here.

## At the field

11. Fly as normal. On a gas plane: a ground run-up, then the flight.
12. After landing: the pop-up appears only if something changed; Keep watching and New normal work.
13. If a limit speaks, note which and when.
14. Note anything that looked or behaved differently from before, however small.

## Back home

15. Copy `scripts/FlightCountData/diag.csv` and the day's SD logs (`logs/<MODEL>-<date>.csv`) to the Mac.
16. Tell QA: "field test done", plus your notes and photos. QA reads diag.csv first, replays the logs,
    and logs everything in FEEDBACK.md.

New in this release (check these too): ____
