# Copywriting open questions, for the single decision queue

Owner: copywriting. Each has a recommendation and what it blocks. Approved wording stays as is until Gihad decides. Ids: inventory (strings.csv) and design findings (team/design/design-system/5-findings.md).

| # | Question | Recommendation | Blocks |
|---|---|---|---|
| Q1 | Widget-list name: the radio shows "Wingman", the handoff says "Wingman (Flight Counter 3)" | Keep "Wingman" on the radio | Build (registerWidget name), README title; tied to brief v2 decision 1 (app name) |
| Q2 / F4 | Pop-up change line: 3.1.0 says "297°, usual 268 to 276, up 21"; the design doc says "318°, usual 285°, up 33°" | Keep 3.1.0 (code wins) | Design's pop-up mockup, QA's acceptance check for the pop-up |
| Q3 | Report change word has no unit ("Up 21"), the spec writes "Up 15°" | Keep 3.1.0 | Design report mockup, QA |
| Q4 | README says the live screen shows "usual full-throttle RPM"; the screen says "Usual run-up" | Fix the README to match the screen | README for 4.0.0 only |
| Q5 | Report count tile (about 17 characters) cuts most statuses, e.g. "Counted this pow.." | Approve tile-only short forms: "Counted", "Can't read log", "Can't read data", "Can't write data", "{n} not saved", "Delete old folder", "Set ignition" | Design count-tile mockup, build of the tile; nothing else |
| Q6 | "Flights before Flight Counter" in Flight Count names the old product | Flight Count: "Flights before Flight Count"; Wingman unchanged | Flight Count settings build |
| Q7 | Change words of 1,000+ show no comma ("Up 1250") while values do ("10,250") | "Up 1,250" | Nothing urgent (rare); build formatter |
| Q8 | "flight log" (counter) vs "flight data" (assistant) for the same fault | Keep both | Nothing |
| Q9 / F7 | Old last-flight panel, "No Wingman flight on this model yet" and its Back button can no longer appear | Drop from the rewrite once QA confirms | Build scope (less code), QA confirmation |
| Q10 / F3 | Strings that may be cut on firmware: undo choice from flight 1000, pop-up explanation lines, the reading line "First flight outside the usual range." | QA measures them (firmware-checks.csv) before any wording is touched | QA simulator run; copy only if a cut is confirmed |
| F5 | Report table shows "Learning 3/5" for the approved "Learning 3 of 5" | Confirmed: keep (3.1.0 shortens it in every table row) | Nothing; closed by copywriting |
| Q11 | Engine profile words (if W-20 is approved): Engine, Engine brand, Engine model, Size (" cc"), Cylinders, helper "Used to compare planes with the same engine later" | Approve with W-20 | W-20 build only |
| Q12 | Description lines: "Wingman: your gas plane's health", "Flight Count: every flight, counted"; optional About rows (Flight data, Help and updates) | Approve the description lines; About rows optional | README, FrSky Suite listing, settings build if About approved |

Fewest answers that unblock the most: Q2/F4 and Q3 (design and QA can finish the report and pop-up), then Q5 (count tile), then Q1 with the app-name decision.
