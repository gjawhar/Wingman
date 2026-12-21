# FlightCountData spec

**spec 1.0** (2026-12-21): the formats Wingman 3.1.0 and Flight Count 4.0.0 write today, frozen.

**The only thing Flight Count and Wingman share.** Each app has its own repo and all of
its own code (Gihad, 2026-12-21). They meet in one folder on the radio,
`scripts/FlightCountData/`, and this document is the agreement on what is in it and how
each app may touch it. Owner: build (spec), QA (the test kit). The file sits at the root of each repo as
`FLIGHTCOUNTDATA_SPEC.md`, byte-identical in both; `qa/contract/KIT_VERSION` holds its
sha256, so a copy that drifts fails CI. Both repos run the same compatibility test
(section 9) on every push.

Spec 1.0 describes what Wingman 3.1.0 and Flight Count 4.0.0 do today. Anything marked
**1.0 rule, not yet in code** is agreed but not implemented, and is tracked in section 10.

## 1. Who may do what

| | Flight Count | Wingman |
| --- | --- | --- |
| Create the folder, `models.csv`, `M<n>.csv` | yes | yes |
| Append to `M<n>.csv`, `diag.csv` | yes | yes |
| Rewrite `models.csv` (section 4 rules) | yes | yes |
| Trim `diag.csv` (section 6) | yes | yes |
| Write `M<n>_wm.csv`, `M<n>_t1..t5.csv`, `M<n>_tidx.csv`, `M<n>_eng.csv` | **never** | yes |
| Read the Wingman files | may, never required | yes |
| Delete or replace the folder or any file in it | **never** | **never** (except its own trace ring, section 7) |
| List a data file in an install ZIP | **never** | **never** |

## 2. The folder

- Looked for in this order: `SCRIPTS:/FlightCountData/`, then `/scripts/FlightCountData/`.
  A spelling that already holds `models.csv` wins, so two apps never split the data.
- If neither holds `models.csv`: create the folder (`os.mkdir`, pcall'd), prove it with a
  write and delete of `probe.tmp`, and use it. The first app to start creates it; the
  other finds it. Install order does not matter.
- If `models.csv` exists but cannot be read: show the error state (dashes, retry once a
  second). Never create a new file over it.
- **1.0 rule, not yet in code:** a `models.csv` whose first line is not the family header
  (section 4) is not family data: leave it untouched, show an error, write diag.

## 3. Reading and writing, both apps

- Read in 2,048-byte chunks; a short chunk is the end. A read shorter than the file's
  size is an error, never "empty" (Flight Counter 1.x lost counts that way).
- An append succeeds only if the file grew by the row (a full card fakes success). A
  failed row is queued and retried once a second, in order; queued rows count on screen.
- A row starts on a new line: if the last line lacks its newline (power cut mid-write),
  the next row is written after a newline.
- Free text has commas and newlines replaced by spaces. Columns are only ever added at
  the end; a reader accepts rows with fewer or more columns than it knows.

## 4. `models.csv`: one row per model

```
# Flight Counter 2 models: key,file,rxid,name,created,v1
M1,/models/model01.bin,12345,SKYWING 88,2026-09-26,
```

| Column | Meaning |
| --- | --- |
| key | `M<n>`, never reused, never renumbered |
| file | model file path when last seen |
| rxid | receiver id when last seen |
| name | model name when last seen |
| created | date the record was made |
| v1 | model name whose Flight Counter 1.x total was used for "Flights before", or empty |

Rules:
- The first line is the family header above, exactly.
- Rewritten only as a whole: write `models.tmp`, then rename it over `models.csv`
  (a direct write if rename fails). A reader that finds no `models.csv` but a complete
  `models.tmp` (with the header) uses the temp file.
- **Merge before rewrite.** Just before writing, re-read `models.csv` and keep every
  record this app does not hold. Records this app holds win. (Flight Count 4.0.0 does
  this; Wingman 3.1.0 does not, see section 10.)
- **A new key** is one above the highest key in the index, skipping any `M<n>` whose
  `M<n>.csv` already exists on the card.
- **A record lost by another app's rewrite** comes back: when a model has no record,
  an unindexed `M<n>.csv` whose latest `id` row names this model's file is this model's
  log, and its record is restored instead of a new key.
- **A brand-new model with Wingman 3.x installed:** Flight Count waits 3 s before adding
  the record, so Wingman 3.x (which cannot merge) files it first. The wait goes once no supported
  Wingman release lacks the merge; that is an app change, not a spec change.

## 5. `M<n>.csv`: the model's flight log, append only

```
ts,date,kind,n,extra
1797830852,2026-12-21,f,1,
```

| kind | n | extra | Meaning |
| --- | --- | --- | --- |
| `f` | 1 | empty | one flight, at `ts` (os.time) |
| `u` | -1 | date of the undone flight | undo: removes the latest remaining flight |
| `b` | count | `v1` when pre-filled from 1.x | flights before logging started; the latest `b` wins |
| `e` | 0 | empty | erase: every earlier row is ignored |
| `id` | 0 | `name \| file` | provenance: the model's name and file at that time |

Totals: Lifetime = latest `b` + flights after the latest `e`, after undos. Today, month and
year count `f` rows by `date`. A row the reader can't parse is skipped, never fatal.

**How a flight is recorded (both apps).** The trigger has been seen off since power-up
(a switch already on at power-up does not count), turns on and stays on for the delay;
then exactly one `f` row is appended. With "one count per power cycle" on, at most one
per model per power-up.

**No double count.** Before appending `f`, an app re-checks the log (section 8); if the
log's latest flight is within 5 s of now, that flight is this one: it shows it and
writes nothing. Two widgets of one app share one counter and never write twice.

## 6. `diag.csv`: field trouble log

```
ts,model,code,detail,app
```
- `app` is the app's name and version (`Flight Count 4.0.0`). Rows from 3.1.0 have no
  `app` column. Details have no commas.
- At most 300 rows: when it passes 350, the writer rewrites the last 300 (best effort;
  a row the other app appends during that rewrite can be lost).

## 7. Wingman's files (Flight Count never writes them)

| File | Rows |
| --- | --- |
| `M<n>_wm.csv` | `flight`: `ts,flight,complete,dur,t1max,t2max,spread,runup,ftRpm,sag,vfr24,vfr9,rssi24,rssi9,flags,limits,reason,ftSec,dropouts,status`; `shown`: `ts,shown`; `adopt`: `ts,adopt,metric;metric`; `sensor`: `ts,sensor,metric,name` |
| `M<n>_t1.csv` ... `_t5.csv` | ring of five flight traces: `#flight,<os.time>,<clock>,<sensor>=<name>;...` then 2 s samples; Wingman removes and rewrites the oldest slot |
| `M<n>_tidx.csv` | `slot,start,counted` per trace marker |
| `M<n>_eng.csv` (W-20, when built) | `ts,eng,brand,model,cc,cyl`; latest row is the current engine |

They follow the model's key, so a rename keeps them and a clone starts without them.
An erase in Flight Count writes `e` to `M<n>.csv` only; Wingman's history stays.

## 8. Living beside the other app

- Each app remembers the size of the model's log as it last read or wrote it. Once a
  second, and just before writing a flight, it compares with the card (`os.stat`); a
  different size means the other app wrote, and the log is read again.
- After its own append, the app records the new size only if the size before the write
  was the one it knew; otherwise the other app's row must still show as a change.
- Without `os.stat` the apps cannot see each other's rows until the next power-up.

## 9. Compatibility test (both repos, every push)

QA's kit (plan: `/mnt/project-files/team/qa/data-contract-test-plan.md`) lives in
`qa/contract/` in each repo, identical files: fixtures with expected totals,
`validate.py` (checks a card against this spec), scripted pilot actions on a fake card,
and `KIT_VERSION` (`spec 1.0, kit N` plus hashes, this file's included). Each repo adds
only `qa/contract/adapter.lua`, mapping the kit onto its own core, and pins the other
app's released core by tag and sha for the cross-app checks. The checks below are the
minimum the kit covers.

Until the kit lands, Flight Count's cross-app checks are `harness/fc_family.lua`,
`qa/datasets/verify.py` and `qa/sim/run_sim_fc.sh`, run against Wingman 3.1.0 frozen in
`qa/fixtures/Wingman-3.1.0/`; the Wingman repo runs the same against a frozen Flight Count 4.0.0.

| # | Check |
| --- | --- |
| C1 | 3.1.0 data (models.csv, logs with `f u b e id` rows, diag without `app`) loads with the same totals |
| C2 | A fresh card: either app creates the folder and `models.csv` with the header; the other finds them |
| C3 | Rows written by app A are read by app B with the same totals, and the reverse |
| C4 | Both apps count one activation: exactly one `f` row |
| C5 | A row from the other app before our own append still syncs (section 8) |
| C6 | Both apps add models: no record lost after both rewrite `models.csv` |
| C7 | A record dropped by a stale rewrite is recovered, not re-keyed |
| C8 | A new key never reuses an existing `M<n>.csv` |
| C9 | Unreadable `models.csv` or log: error state, nothing written over it |
| C10 | Every new `diag.csv` row has the `app` column; 3.1.0 rows still read |
| C11 | Flight Count never creates or writes a Wingman file |
| C12 | Unknown extra columns and unparsable rows are skipped, not fatal |

## 10. Open items

| Item | Status |
| --- | --- |
| Wingman 3.1.0 does not merge `models.csv` or sync logs | Known; fixed when Wingman 4 adopts this contract. Until then, Flight Count's recovery and 3 s wait cover it, and one app per model is the supported setup |
| Family-header check on `models.csv` (section 2) | Agreed 1.0 rule; not yet in either app |
| Log reads are whole-file in one wakeup (~117k instructions at 1,000 flights) | Accepted exception (BUDGETS.md); each repo slices it in its own rewrite |

## 11. Changing the spec

A change is a new spec version (1.1 for an added file or trailing column, 2.0 for a
changed meaning): written here first, approved by Gihad when it
changes what a pilot sees, implemented in both repos, and proven by the compatibility
test with old data in the new app and new data in the old app (BEST_PRACTICES 9e).
It lands as two PRs, one per repo, with the same spec file and `KIT_VERSION`; neither
merges until both are green. Build signs off the spec, QA the kit.

**Implementation catching up is not a spec change.** When an app starts following a rule
already written here (for example Wingman 4 merging `models.csv` before its rewrite), the
spec stays 1.0; only the "not yet in code" note in section 10 goes, and the kit's KNOWN
case for it becomes a hard check once the other repo pins that release.
