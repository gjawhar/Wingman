# Feedback log

Every field note, friend's report, GitHub issue and diag.csv finding, newest first. QA writes each entry within a
day of hearing it. Product management folds items into the roadmap and evidence log; build folds lessons into
BEST_PRACTICES.md once Gihad approves.

## Format

| Field | What goes in it |
| --- | --- |
| Date | When it was seen (not when it was logged) |
| Who | Gihad, a friend (no names), a GitHub issue number |
| App and version | e.g. Plane health 4.0.0 |
| Radio and Ethos | e.g. X20RS, Ethos 1.6.6 |
| What was seen | In the pilot's words |
| Evidence | diag.csv rows (codes only), photo file name, log file name; nothing personal |
| Use case | The id it touches (S-18, W-06), or "new" |
| Severity | Blocker (data at risk, crash, wrong count) / Major (wrong screen or words) / Minor / Idea |
| Next | Fixed in <version> / roadmap / not doing (why) / waiting on <who> |

## Log

| Date | Who | App and version | Radio and Ethos | What was seen | Evidence | Use case | Severity | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-21 | QA (firmware simulator) | Wingman 4.0.0 pre-release | X20RS, Ethos 26.2.1 (sim) | Settings page: "Wingman settings error ... wm_host.lua:116: attempt to index a boolean value (local 'src')"; Plane rows missing | QA shot settings-error-X20RS.jpg; 3.1.0 has the same storage.read into src (its line 110) | W-17 | Blocker | Root cause (QA, 19:30): 4.0.0's adoptStored dropped the wmOn read, so positional widget storage shifts every later value one slot (kill=true, t1 src=true). Fix = read in write order; asSrc guard kept. 3.1.0 reads in order: not affected |
| 2026-12-09 | A friend | Wingman 3.0.1 | X20 Pro, Ethos 26 | "Wingman settings error" after the first sensor row | message cut to config.lua:1 | W-17 | Blocker | Fixed in 3.0.2; not yet confirmed on that radio |
| 2026-12-01 | A friend | Wingman 3.0.0 | X20 Pro, Ethos 26.2.0 | "Lua has used too much RAM, it has been killed" beside Nice Flight! and Throw Trainer | | S-21 | Blocker | Fixed in 3.0.1 (modules load on first create) |
