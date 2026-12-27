# Budgets (build role)

Status: proposal, 2026-12-21. Hard limits CI enforces for every app on every push, once
the smoke harness covers the family apps (QA owns the harness, build owns the numbers).

## Which numbers apply now

Gihad approved the limits on 2026-12-21; they are rule 4f in `BEST_PRACTICES.md` (repo
root). **QA and build sign against the "Limit" column below**: create 3k, wakeup 5k
steady and 10k for any tick, paint 10k, event 3k, settings page 8k. The older figures
(wakeup 10k, paint 12k) no longer apply.

## Memory limits (BEST_PRACTICES 4f, Gihad 2026-12-22)

| App | Held after power-up | Peak during a flight | Data | Check |
| --- | --- | --- | --- | --- |
| Wingman | 650 KB | 1,450 KB | history shaped like the pilot's | `qa/budget/wm_4f.py` (Wingman repo) |
| Wingman | 750 KB | 1,750 KB (was 1,700; Gihad 2026-12-24 for 4.2.0) | 1,000-flight log | same |
| Flight Count | 225 KB | 380 KB (power-up, log read, other app's row, paints, a counted flight; was 325, Gihad 2026-12-25) | 220-flight made-up log | `qa/fc_mem.py` (Gihad 2026-12-23) |
| Flight Count | 350 KB | 710 KB (was 620, Gihad 2026-12-25) | 1,000-flight made-up log | same |

Wingman 4.1.1 measured 625/1,395 (pilot-shaped) and 721/1,690 (1,000 flights), held and
peak after a settings and Compare visit (the check opens both before it measures). 10 KB of
peak headroom at 1,000 flights: the next feature that holds more finds its own room or asks
for a higher limit.

Peak grows faster than held (Wingman 4.2.0, 2026-12-24): under the lupa harness the 1,000-flight
flight peak rose about 2.8 KB for each KB held more (41 KB of padding added 114 KB of peak;
4.2.0's 11 KB of extra code added about 50 KB). Budget a feature's held memory at roughly a
third of the peak room it needs. Wingman 4.2.0 measured 628/1,419 and 724/1,710.

Flight Count 4.0.1 measured 203/272 and 312/551. A run that also counts a flight peaks at
343 KB (220) and 642 KB (1,000), mostly garbage from the append and re-read. Since
2026-12-25 (Gihad) the peak limits 380 / 710 KB cover that run too, and `qa/fc_mem.py` gates it.

## Instruction limits per callback

Ethos aborts a callback past an instruction budget ("Max instructions count reached").
Measured limits differ: 20k (Rotorflight), about 26k (paint, another pilot's X20 on 1.6),
33-40k (paint, 26.1.2 simulator). Our own probe P6 on Gihad's X20RS, Ethos 1.6.6
(2026-12-21): **paint stops between 20k and 25k; wakeup ran 200k without a stop**; an
aborted paint does not kill the script. Our paint limit (10k) keeps half the 1.6.6 cap
in reserve; the wakeup limits are our own margin and the guard against 26.2's caps.

| Callback | 3.1.0 today (smoke, lupa, 2026-12-21) | Old limit (before 4f) | Limit (BEST_PRACTICES 4f) | Where measured |
| --- | --- | --- | --- | --- |
| Power-up (main.lua body + init) | 0 modules loaded | 0 modules | 0 modules, 0 files opened (build checks) | tools/build.py load check |
| create, module load included | 2,929 | 3,000 | 3,000 (build checks) | smoke, 1,000-flight log |
| wakeup, steady | mean 861, worst 2,000 | 10,000 | 5,000 | every tick of a scripted flight |
| wakeup, any (power-up, model switch, loads) | 121,400 (history load) | 10,000 | 10,000 | same, all phases |
| paint, every view | worst 9,100; Report 4,800 warm, 8,100 first | 12,000 | 10,000 | every view, every slot size, both themes |
| event | 100 | 3,000 | 3,000 | wheel, keys, taps, cold caches |
| settings page build | 2,471 (Wingman on) | none | 8,000 | assistant on, five sensors set |

The 121k wakeup was Wingman 3.1.0's known gap: the history load at power-up must be
resumable slices (BEST_PRACTICES 4e). Flight Count does this from 4.0.1; Wingman's rebuild must too.

### Accepted exceptions

| App, version | Callback | Figure | Why accepted | Ends when |
| --- | --- | --- | --- | --- |
| Flight Count 4.0.1 | the whole-file fallback read (cnt_core loadLogWhole): only after two stepped reads of the same log failed, e.g. a firmware that drops open file handles between wakeups | ~117k at 1,000 flights (4.0.0's read), once, with a `load_whole` diag row | rare by construction (never seen in the simulator or harness outside a planted fault); without it such a firmware would never show counts; Gihad's X20RS on Ethos 1.6.6 ran a 200k wakeup without an abort (probe P6, 2026-12-21) | the fallback is made stepped too, or no `load_whole` row appears in field diag logs through one season |

Closed: Flight Count 4.0.0's first-load and re-read wakeups (117,573 at 1,000 flights).
Flight Count 4.0.1 reads the log one 2 KB step a wakeup (BEST_PRACTICES 4e): heaviest wakeup
8,267 at 1,000 flights, 17 wakeups to finish (`harness/fc_budget.py`).

Not accepted: create reading the log (94k at 1,000 flights in the first Flight Count
build). BEST_PRACTICES 4 already requires create under 3k whatever the log size.

Count like the radio (BEST_PRACTICES 4f): lcd functions are mocked as plain table entries so
each call counts once, as a C call does on the radio.

## Slot sizes and data

- Slot sizes: 800x480 (full screen), 784x294 (standard full page), 784x132, 388x132,
  and the small cells. Plane health is full page only; it must still paint its
  "needs a full page" state cheaply in smaller slots.
- Worst-case data: 1,000 counter flights in one model log; diag.csv at its 300-row cap;
  200 health rows; five full traces; one 300-row flight; 20 models in models.csv.
- Both themes (light, dark).

## Size and memory

| Measure | 3.1.0 today | Limit | How |
| --- | --- | --- | --- |
| Compiled code (string.dump, Lua 5.4) | 164.7 KB, all nine files | Plane health no larger than 3.1.0; Flight Count at most 40% of Plane health (counter files are 66.2 KB today) | build, on dist/ |
| Lua heap after a worst-case load | not measured yet | baseline first (QA), then no growth without a reason in the PR | `collectgarbage("count")` |
| diag.csv | 300 rows | 300 rows across all apps | unchanged |

## Static analysis

| Check | 3.1.0 today | Limit |
| --- | --- | --- |
| tools/lua_lint.py on the radio folder | 0 problems | 0 |
| LuaLS errors (Ethos definitions) | 0 | 0 |
| LuaLS warnings | 59 (24 need-check-nil, 18 param-type-mismatch, 6 deprecated, 5 cast-local-type, 3 redundant-parameter, 2 undefined-field, 1 assign-type-mismatch) | not above 59; new code adds none |

## Changing a budget

A limit changes only with a measured reason (a hardware probe or simulator abort log),
written in the PR and here, with build's and QA's sign-off.
