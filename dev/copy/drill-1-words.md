# Gate drill 1: words gate on the counter idle screen (784x294)

Rehearsal for product management's drill-1 (team/drill-1.md). Screen: the flight count page in the idle state, standard full page 784x294, as Flight Count will show it (no report button) and as Wingman shows it today. Keep behaviour: no wording changes.

**Timing:** started 05:26 UTC, width run 05:26 (7 s), checklist signed 05:28 UTC. About 2 minutes, against the 2-hour target. Nothing waited on another role, because the strings already exist in 3.1.0 and the inventory had them; a new screen would add drafting time and, for new sentences, Gihad's approval.

**What was unclear:** (1) the room for the header's last-flight text depends on whether the report button is drawn: Flight Count has none (450 px), Wingman's counts page has it (201 px with a 290 px model name). The inventory now records both. (2) The idle status line shows the trigger switch's Ethos name, which we don't control; "LS12" used as the long case.

## Strings on the screen

| Id | String (worst case) | Room / estimate (px) | Result |
|---|---|---|---|
| C04 | {model name}: CARF EXTRA 330 SC 2 | 290 / 269 | tight, pilot data, cut with ".." |
| C01 | No flights logged yet | 450 / 157 | fits |
| C02 | Last flight today 12:59 PM | 450 / 199 | fits |
| C03 | Last flight 12/31/26 12:59 PM | 450 / 228 | fits |
| C14 | Today, Lifetime (drawn TODAY, LIFETIME) | 108 / 47, 136 / 62 | fits |
| C15 | {Mon} or Month | 108 / 53 | fits |
| C16 | {yyyy}, Since 12/31, Year | 136 / 84 | fits |
| C17 | incl. 12500 earlier | 136 / 116 | fits |
| C18 | Flights per month | 448 / 145 | fits |
| C19 | avg 125 | 100 / 52 | fits |
| C20 | Sep 2026 | 120 / 61 | fits |
| C21 | 12500 earlier | 300 / 129 | fits |
| C22 | logging started 12/31/26 | 300 / 163 | fits |
| C11 | Trigger LS12 - 10 s delay | 290 / 187 | fits |

Width tool: `python3 tools/copy_width.py --file drill-idle-checks.csv` -> 15 checks, exit 0.

## Sign-off checklist

- [x] Every string on the screen is in the inventory with its id, status and source (C01-C04, C11, C14-C22)
- [x] Approved 3.1.0 wording is unchanged, character for character
- [x] Words match the glossary; no judging words
- [x] Sentence case; capitals only for the drawn-in-capitals labels
- [x] " - " before an action ("Trigger LS12 - 10 s delay"); no full stops on labels or status lines
- [x] Numbers, units, dates and times in the guide's formats (12:59 PM, 12/31/26, 10 s)
- [x] Status words: none on this screen
- [x] Short forms: the idle status line has none and needs none at 784x294; on the strip (214 px) it fits (187 px)
- [x] Width tool run at worst-case values: nothing over; one tight (C04, the pilot's model name), listed for QA's firmware check
- [x] App name: not on this screen; strings identical in Flight Count and Wingman
- [x] README / release notes: not part of this drill
- [ ] Render snapshot / simulator screenshot matches the inventory (after build; QA's sim screenshot in the drill)

Signed off by copywriting, 2026-12-21 05:28 UTC.
