# Words gate: Flight Count 4.0.0 (lift and shift of Flight Counter 2.0.1)

Source: FlightCount2/ at commit 76e5cec (Flight Counter 2.0.1). Copywriting, 2026-12-21.

**Result: the string set is Flight Counter 2.0.1's, unchanged, except the three strings that name the app.** All other pilot-facing strings (settings rows, status lines, tile labels, chart words, units and formats) stay character for character; they match inventory ids C01-C27 and S01-S20.

| Where (2.0.1) | 2.0.1 | Flight Count 4.0.0 | Why |
|---|---|---|---|
| main.lua:81 widget name | "Flight Counter 2" | "Flight Count" | The new app's name (identity on Gihad's card) |
| config.lua:72 Version row | "Flight Counter {version}" | "Flight Count {version}" -> "Flight Count 4.0.0" | Names the app |
| main.lua:45 error line | "Flight Counter error {message}" | "Flight Count error {message}" | Names the app (inventory C29) |

Flagged, recommendation in brackets:

1. **"Flights before Flight Counter"** (config.lua:34) names the old product. [Keep it for 4.0.0: a lift and shift keeps requirements and wording; the words still read as "flights before you started counting". A rename to "Flights before Flight Count" is open question Q6 for a later release.]
2. **"# Flight Counter 2 models: ..."** (core.lua:140, 157) is the header line written into models.csv, not shown to the pilot. [Keep exactly: Wingman 3.1.0 recognises models.csv by this text (core.lua:288), so changing it would break the shared data.]
3. **"Pre-filled {n} from v1 - check in Settings"** (core.lua:425) appears only when Flight Counter 1 counts are found. [Keep.]
4. **No old-folder warning.** 2.0.1 has none, and Flight Count's new key does not clash with scripts/FlightCount2. [Add nothing.] If build adds one, use Wingman's approved wording: "Delete the old FlightCount2 folder from scripts".
5. **Technical reasons in Settings** ("not readable yet (open failed)" and the others) are 2.0.1 behaviour. [Keep.]

Width: "Flight Count 4.0.0" 178/350 px on the settings row; "Flight Count error ..." is shorter than "Flight Counter error ..." in every slot. Flight Counter 2.0.1's known findings from the inventory apply unchanged: on the full-width strip, "Can't read flight log - retrying" and "{n} flights not saved yet - retrying" run a few pixels over (C05, C09; confirmed on Ethos 26.2.1).

Release notes: apps/flightcount/RELEASE_NOTES.md. README section: apps/flightcount/README-section.md (template sections: what it shows, Flight Count and Wingman, settings, installation).

Sign-off checklist:
- [x] Every string is in the inventory (C, S ids) or listed above
- [x] Approved wording unchanged except the three app-name strings
- [x] Glossary, capitals, punctuation, units as in the guide
- [x] Width checked; no new over-width strings
- [x] App name only in the widget list, Version row and error line
- [x] Release notes and README follow the templates, quote screen words exactly, no code names
- [ ] Simulator screenshots match (QA)

Signed off by copywriting, 2026-12-21.
