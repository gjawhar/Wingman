# Release scope: Flight Count 4.0.0

Date 2026-12-21 · Status: Draft (PM), for the Flight Count release thread · Source request: Gihad 15:14 UTC, "lift and shift of the flight count ... exactly the same requirements as there are today, except for any changes to the architecture where there could be shared data between Wingman and Flight Count".

Factual spec: FLIGHT_COUNTER_SUMMARY.md on main (Flight Counter 2.0.1, commit 76e5cec). Where a use case in the brief (https://claude.ai/artifact/YQnLWD1J4sVDhi7aU6wgdM) describes 3.1.0's Wingman counter and 2.0.1 differs, **2.0.1 wins** for this release; the differences are listed below.

Identity (on Gihad's decision card, recommended): name "Flight Count", folder scripts/FlightCount4/, key flcnt40, version 4.0.0.

## In this release

| Use case | Mark for 4.0.0 | Criteria QA must check | Notes against 2.0.1 |
|---|---|---|---|
| S-01 Count from a trigger switch | Keep | S-01.1-.4 | Delay counts on whole seconds (os.time), as 2.0.1 |
| S-02 Count each activation once | Keep | S-02.1-.2 | |
| S-03 One count per power cycle | Keep | S-03.1-.3 | |
| S-04 No phantom flight at power-up | Keep | S-04.1-.2 | |
| S-05 Several widgets count once | Keep | S-05.1-.3 | 5 s dedupe as 2.0.1 |
| S-06 See my flight counts | Keep | S-06.1-.6 | |
| S-07 Status line | Keep | S-07.1-.2, plus "Loading..." and "Pre-filled N from v1 - check in Settings" (2.0.1 §3 status table, 9 entries in that order) | 2.0.1's list is the reference |
| S-08 Fit every slot size | Keep | S-08.1-.5 (full, wide, half, small, tiny as 2.0.1 §3) | |
| S-09 Follow the radio's theme | Keep | S-09.1-.2 | |
| S-10 Wheel, keys and touch | **Keep as 2.0.1: no input** | The widget registers no event handler and takes no key or touch; Ethos keeps every key | 3.1.0's count-page keys belong to Wingman, not here |
| S-11 Settings per model | Keep | S-11.1-.5 | Version row reads "Flight Count 4.0.0" |
| S-12 Flights before | Keep | S-12.1-.2 | Row label stays "Flights before Flight Counter" (no wording change; copy's B2 is not in this release) |
| S-13 Undo | Keep | S-13.1-.4 | |
| S-14 Erase | Keep | S-14.1-.3 | |
| S-15 Rename | Keep | S-15.1-.2 | |
| S-16 Clone starts at zero | Keep | S-16.1-.2 | |
| S-17 Switch models | Keep | S-17.1-.2 | |
| S-18 Never zeros over a bad read | Keep | S-18.1-.4 | |
| S-19 Write retry | Keep | S-19.1-.3 | |
| S-20 Data safe and readable | Keep | S-20.1-.4 | |
| S-21 Load safely | Change (architecture) | S-21.1-.4 | 2.0.1 loaded its modules at the top; 4.0.0 uses the shared loader (RAM fix from Wingman 3.0.1) |
| S-23 Pre-fill from Flight Counter 1.x | Keep | S-23.1-.3 | |
| S-24 Install Flight Count | Change (shared data) | S-24.1-.4 | Own key, folder and name; counts from FlightCountData show at once; trigger picked again. S-24's "same warning" edge case for an old FlightCount2 folder is **out** (no new wording) |
| S-25 Both apps on one model | Change (shared data) | S-25.1 only against Flight Count itself (it never writes a second row within 5 s of a flight already in the log), S-25.3-.4 for Flight Count's own models.csv writes (re-read before rewrite) | Wingman 3.1.0 has neither guard: see risks |
| S-26 Know which app | Change (name only) | S-26.1-.2 | Error text "Flight Count error ..." and widget name "Flight Count" replace "Flight Counter 2"; nothing else |
| S-27 diag names the app | Change (shared data) | S-27.1-.3 | |
| S-28 Find or create the data folder | Change (shared data) | S-28.1-.6 (S-28.6 with Wingman 3.1.0 as the other app) | 2.0.1 already finds or creates the folder (§1); 4.0.0 adds the family-data check and never-replace rules |

## Not in this release (not-doing for 4.0.0)
- No new screens, no layout changes, no new settings rows.
- No wording changes beyond the app name and version (copy's B1-B7 proposals wait).
- No touch or key handling (2.0.1 had none).
- No warning about an old FlightCount2 folder (2.0.1 had none; Wingman keeps its own).
- S-22 (upgrade from 3.1.0 into Wingman) belongs to the Wingman release; all W use cases are out.
- No change to Wingman 3.1.0 in the field.

## Compatibility
- Reads: FlightCountData/models.csv and M<n>.csv written by Flight Counter 2.x and Wingman 3.x; FlightCount/Files/ (1.x, read-only).
- Widget key flcnt40 (new): pilots add the widget and pick the trigger again; counts carry over.
- Radios: X20RS on Ethos 1.6 (harness + Gihad's radio), Ethos 26.2.1 in the simulator (X20RS, X20S).

## Risks to resolve before release (PM view)
1. **Flight Count beside Wingman 3.1.0 on the same model.** 3.1.0 has no cross-app dedupe, so if both count one model, a flight can be written twice (Flight Count can skip a row Wingman just wrote, not the reverse). Agree with the release thread: release notes say "use one app per model for now".
2. **Flight Count beside Wingman 3.1.0 on different models of the same radio.** 3.1.0 rewrites models.csv from its in-memory copy when it adds or renames a model, so it can drop a record Flight Count added since 3.1.0 last read the file. One app per model does not prevent this. QA: test it in the harness (Wingman 3.1.0 core and Flight Count 4.0.0 core on one fake file system: Flight Count adds model B, then 3.1.0 adds model C). If B's record is lost, build either makes Flight Count rebind a model whose record vanished to its existing M<n>.csv (by model file, as 2.0.1's restore path does), or the notes add "not yet on a radio that runs Wingman 3.1.0". PM recommends the rebind fix if it is small, since Gihad runs Wingman on his gas planes.
3. **Totals when the other app writes.** Flight Count reads a model's log at load; rows Wingman adds while Flight Count runs show after the next load. Acceptable with one app per model; say nothing in the notes unless QA finds a visible effect.

### Resolution of risk 2 (release thread, 2026-12-21 15:25 UTC, PM accepted)
- harness/fc_family.lua shows that Wingman 3.1.0's rewrite from an out-of-date copy does drop Flight Count's record (logged as KNOWN).
- Fix: Flight Count restores the record when the log's id rows name that model's file, so no counts are lost (the Carf keeps its 2 flights), and Wingman's next new model skips that key.
- Small change to S-25 (not visible to pilots): when Wingman is installed, Flight Count waits 3 s before filing a brand-new model, so that Wingman 3.1.0 files it first and both apps share one record. PM accepts this as part of the shared-data change Gihad allowed. A flight can't be counted in those 3 s, because a switch already on at power-up doesn't count and the trigger delay still applies. QA should confirm the wait never loses or delays a count.
- What remains: Flight Count and Wingman 3.1.0 on the same model both count the same activation. Covered by the "use one app per model for now" line in the notes.

## Exit criteria
- [ ] Every listed criterion passes, traced in qa/traceability.csv
- [ ] Render snapshots of every 2.0.1 layout match, except the name/version strings
- [ ] Upgrade test: a copy of 3.1.0 / 2.0.1 FlightCountData shows the same counts in Flight Count 4.0.0
- [x] Risk 2 tested and resolved (fix or note): fixed, see below
- [ ] Release notes and README from copy's templates, signed by copywriting
- [ ] PM sign-off on criteria; Gihad's go to publish

## How we'll know it worked
- Gihad installs it from FrSky Suite, adds it to a model, and sees that model's existing counts with no other difference from Flight Counter 2.
- diag.csv after the first field day shows no new error kinds.
- We record what each gate cost in team/release-1-retro.md for the Wingman rebuild.
