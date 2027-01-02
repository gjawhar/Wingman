# Open questions for Gihad: one queue

Owner of the queue: product management. Ordered so the fewest answers unblock the most work. Each item: owner, recommendation, what it blocks. Updated 2026-12-21. Sources: brief v2, design 5-findings.md, copy open-questions.md (team/copy/), build architecture proposal and BEST_PRACTICES_PROPOSAL.md, QA test plan.

## A. Answer these first (they unblock design, copy and build)

| # | Question | Owner | Recommendation | Blocks | Merges |
|---|---|---|---|---|---|
| A1 | Approve brief v3 (Wingman always on with a mini counter; Flight Count = Flight Counter 2 again) and its remaining 7 decisions | PM | Approve as recommended in the brief | Design gate 1, everything after | Brief decisions 1-8; design F9 (closed by W-21); tile tap: decided 2026-12-21, does nothing; smaller slots show the result word plus Today / Lifetime (W-21); mockups https://claude.ai/artifact/YYW23nMrNnyywxZdQzyoFG |
| A2 | Where 3.1.0's code and the older docs or screenshots disagree, the code is the reference | PM, design, copy | Yes: today's code is "today's behaviour" | Mockups and wording inventory | Design F1 (handoff PNGs older than 3.1.0), F4 and copy Q2 (pop-up line reads "297°, usual 268 to 276, up 21"), copy Q3 ("Up 21", no unit), F5 ("Learning 3/5" in the table, closed by copy), copy Q1 (widget list shows "Wingman"). The brief's quotes already follow the code |
| A3 | Approve build's 15 BEST_PRACTICES.md additions | Build | Approve all; they are written from today's incidents | Build on the template; the existing BEST_PRACTICES.md edit | Build proposal 3b, 4c-4f, 9b-9e, 10b, 12a-12e |
| A5 | Fast lane for Keep work: a Keep use case that changes no screen skips your mockup approval; design signs off the render against the 3.1.0 snapshot instead | PM (from drill 1) | Yes: most of the rewrite is Keep, and your approval is the longest wait in the drill | Lead time on every Keep screen; first case: design's "counter page, idle: same as 3.1.0" (diff 0.02-0.05%, anti-aliasing only) | Drill 1 finding |
| A4 | Which radio and Ethos version is each of yours on today? | QA | (Fact needed) | QA's sign-off radios, the font matrix | QA plan decision 3; environment notes |

## B. Small Change proposals (each a yes or no)

| # | Question | Owner | Recommendation | Blocks |
|---|---|---|---|---|
| B0 | New Wingman v4 words: before the first flight "No flights yet", "Not flown yet", "Learning 0/5"; tile "Trigger SF↓", "Counting 3 s", "Flight logged", "Counted", "No trigger", "Can't read log" | Copy | Copy proposes final wording with width checks; approve with the mockups | Wingman v4 mockup sign-off |
| B1 | Short status forms on the report's count tile ("Counted", "Can't read log", "Set ignition", ...); the status line keeps full wording | Copy | Yes (today it cuts to "Counted this pow..") | Count tile mockup |
| B2 | "Flights before Flight Count" as the row name in Flight Count only | Copy | Yes (the old name points at a retired product) | Flight Count settings mockup |
| B3 | "Up 1,250" with a thousands comma | Copy | Yes (values already show "10,250") | Report wording |
| B4 | Drop screens 3.1.0 can no longer show (old last-flight panel, "No Wingman flight on this model yet", its Back button) | Build, copy | Yes, once QA confirms they're unreachable; nothing visible changes | Rewrite scope |
| B6 | Engine profile words, if W-20 is approved: Engine, Engine brand, Engine model, Size (" cc"), Cylinders, helper "Used to compare planes with the same engine later" | Copy | Approve with W-20 | W-20 build only |
| B7 | Description lines "Wingman: your gas plane's health" and "Flight Count: every flight, counted"; optional About rows | Copy | Approve the description lines; About rows optional | README, FrSky Suite listing |
| B5 | Detail page and live screen use the full height at 800x480 (design F2) | Design | Not in the rewrite (keep exactly); put on the roadmap as Later | Detail and live mockups at full screen (none if not in the rewrite) |

## C. QA plan choices

| # | Question | Owner | Recommendation | Blocks |
|---|---|---|---|---|
| C1 | Run the firmware simulator in GitHub Actions on the rewrite branch; your Mac for hands-on looks | QA | Yes (already green on QA's branch: X20RS and X20S) | CI gate |
| C2 | Keep your real flight data off GitHub; real-data upgrade test and Skywing replay run on your Mac | QA | Yes (the repo is public) | Upgrade test plan |
| C3 | Drive your radio over USB for screenshots | QA | Not now; later with you present | None |
| C4 | Look at the light theme in sun at the field (design F8: yellow and green text are faint on white) | Design | Yes, next field day; a darker light-theme yellow/green would be a later proposal | None now |

## D. Team resolves without Gihad (listed so nobody asks him)

| Item | Owner | How |
|---|---|---|
| Probes P1-P4: one Lua state for two apps? which 7-character key works beside flcnt20? file size or seek? lcd.isVisible, getMemoryUsage, setpause on 1.6 and 26? | Build + QA | Simulator macro (26.x) and Gihad's X20RS (1.6) at the next radio session. P2 feeds decision 4 |
| Cut or tight strings on the radio: detail reading line (F3), report short vs full names (F6: closed in drill 2, full names fit at 800x480 on 26.2.1), undo choice past flight 1000 and pop-up lines (copy Q10) | QA | Simulator screenshots at 784x294 and 800x480 |
| Fonts on Ethos 26, X14, X18; small and tiny slot sizes (F10) | QA | Simulator measurements into the slot matrix |
| Real pop-up dialog for the reference set (F11) | QA | Simulator capture |
| README says "usual full-throttle RPM" on the live screen; the screen says "Usual run-up" (copy Q4) | Copy | Fix the README at the next release; no app change |
| "flight log" vs "flight data" in two messages (copy Q8) | Copy | Keep both (no change) |
