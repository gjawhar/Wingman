# Family probe: 15 minutes on the radio

Four questions the rewrite depends on, answered by one throwaway widget. Run it on the
X20RS (Ethos 1.6) and, if you can, the X20 Pro (Ethos 26). Nothing touches your flight
data or your Wingman install.

## What you do

1. Copy the two folders `probe/FamProbeA` and `probe/FamProbeB` into `scripts/` on the
   radio (SD card or internal storage, wherever Wingman is). Keep Wingman where it is.
2. Reboot the radio.
3. On any model, add a full-page screen and put the widget **FamProbe A** on it.
   Wait about five seconds: six lines appear, ending with `END DONE`.
4. While adding the widget, look at the widget list: do you see **FC key flcnt40** and
   **FC key fltcnt4**? Note yes or no for each.
5. Take a photo of the screen, or send `scripts/FamProbeA/results.txt`.
6. Remove the screen, then delete both folders and reboot.

## What we learn

| Line | Question | Why it matters | What each answer means |
| --- | --- | --- | --- |
| P0 | Which radio and firmware | Labels the results | - |
| P1 | Do two apps share one Lua memory? | Flight Count and Plane health on one model: can they see each other's counts in memory, or only through the files? Also confirms why apps must never use `require` | SHARED: both apps can share an in-memory note of the last flight. SEPARATE: they coordinate through the files only (already planned) |
| P2 | Which new 7-letter widget key works for Flight Count? | Flight Count's key (product decision 4) | A key that shows in the list works; we pick flcnt40 if it does |
| P3 | Can an app read a file's size without reading the whole file? | Lets one app notice the other app added a flight, cheaply | SIZE_OK: cheap check each few seconds. NO_SIZE: re-read the end of the log instead |
| P4 | Do the memory and visibility tools exist? | Proposed rules 4c and 4d (save RAM, idle when hidden) | Each item says yes (a value) or `no:`; a `no` drops that part of the rule |

The probe was checked in the harness (both apps loaded in one Lua state, all lines
written). QA can also run it in FrSky's simulator for Ethos 26.2 before you do.
