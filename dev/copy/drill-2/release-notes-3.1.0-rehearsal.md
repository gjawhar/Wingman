<!-- REHEARSAL for gate drill 2: Wingman 3.1.0 release notes rebuilt from templates/release-notes-template.md.
     Not for publishing (3.1.0 is already released). Compared with the published notes below. -->

The flight report is now the home screen, with bigger text and a layout that adapts to Ethos's full-screen mode.

- **Two screens instead of three.** With the Wingman assistant on, the home screen is the last flight's report: every value, the plane's usual range, its status and your limits. A Today / Lifetime tile opens the flight count page with the month, the year and the 12-month chart; Return brings you back. With the assistant off, the flight count page is still the home screen. The live screen is unchanged.
- **Easier to read.** The report is one font size bigger, with no scrolling. The hint line and the Back button are gone.
- **Full-screen layout.** On Ethos's full-screen layout the flight facts move into a band across the top, and the table uses the whole width in a larger font.
- **Clearer status words.** "Not compared" is replaced by "Short run-up" (full throttle held on the ground for less than 4 s), "No run-up" (none, or one that ended less than 10 s before takeoff, so it counted as the takeoff roll) and "Not enough data" (less than 10 s at full throttle in the air). Each row's detail page says why.
- **The time reads as a time.** "Landed 4:31 PM" and "6 min 37 s" replace "4:31 PM - 6:37".

Also includes the 3.0.2 settings-page fix for Ethos 26. Your flight counts and Wingman history in `FlightCountData` are kept.

Install: download `Wingman-v3.1.0.zip` below (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `Wingman` folder into the radio's `scripts` folder so the path is `scripts/Wingman/main.lua`. Restart the radio afterwards.

---

## Copy check (sign-off for the release step)

- [x] Follows the template: headline sentence, bold-titled bullets, data line, install line
- [x] Every quoted screen word matches the inventory: "Not compared" (R12), "Short run-up", "No run-up", "Not enough data" (R12), "Landed 4:31 PM" (R03), "6 min 37 s" (R04), "Flight report" not quoted
- [x] Glossary: "Wingman assistant", "flight count page", "live screen" (published notes said "live pre-flight screen"; glossary term is "live screen"), "usual range", "takeoff roll"
- [x] Numbers: "4 s", "10 s" with a space
- [x] No code names
- [x] Data line names `FlightCountData`

Differences from the published 3.1.0 notes (all wording, no facts changed): "assistant" -> "Wingman assistant" (glossary), "live pre-flight screen" -> "live screen" (glossary), the three status words folded into one bullet sentence. The published notes stay as they are.
