# Words gate SOP

**Where it sits:** use cases (PM, Gihad approves) -> mockup (design, Gihad approves) -> **words (copywriting)** -> build -> checks -> simulator -> QA -> release.

**Turnaround targets**
- One screen, dialog or message set: signed-off string list within 2 hours of the request.
- README section, release note, About text: within 1 hour.
- A string change found in code review: within 30 minutes.
- If a target will slip, say so in the thread at once with the new time.

**Inputs** (from design or PM, posted in the copywriting thread or on the PR)
- The approved mockup or screen list, the use-case ids, every slot and layout it appears in (standard 784x294, full screen 800x480, strip, half, small, settings, dialog), worst-case values.

**Steps**
1. **Inventory.** Find each string in `strings.csv`. Approved 3.1.0 wording is copied character for character. A new string gets a new row: id (C counter, S settings, H Wingman screens and settings, R report, D detail, L live, P pop-up, E engine profile, N naming), app, screen, element, kind, text with `{placeholders}`, status `Proposal`, source.
2. **Write.** New words follow the wording guide: glossary terms, sentence case, units and number formats, message shapes, short forms for any status line that can reach the strip or the count tile.
3. **Width check.** Add one `width-checks.csv` row per slot at worst-case values (5-digit counts, 12/31, 12:59 PM, 10,000+ RPM, the longest status word, a 290 px model name). Run `python3 tools/copy_width.py --file width-checks.csv`. No new row may be `over`. List `tight` rows for QA to confirm on firmware.
4. **Approval.** Any change to approved wording, and any new pilot-facing sentence, goes to Gihad as a proposal (old -> new, why, width) through the coordinator. Not signed off until he approves.
5. **Sign-off.** Paste `signoff-checklist.md`, ticked, with the inventory ids, on the PR or thread.
6. **After build.** Compare the render snapshots (`harness/render.py`) and the simulator screenshots with the inventory, word for word; any difference blocks the gate.
7. **Release.** Draft the release note from the template; sign it off before Gihad publishes.

**Outputs:** updated `strings.csv` / `width-checks.csv` on the repo branch claude/project-thread-kxg4s6 (merged into QA's integration branch; never main), the ticked checklist, proposals for Gihad.

**Blocking:** copywriting blocks the gate for a changed approved string without approval, a string over its room, or a word outside the glossary. Disagreements go to Gihad with a recommendation.

**Width method:** `copy_widths.json` holds per-character widths (Roboto scaled to Ethos fonts measured in the X20RS simulator; about +/-5%). The radio's own `lcd.getTextSize` is the truth: QA's FCFonts probe or the WASM simulator confirms tight strings. The lupa harness measures wider than the radio, so harness renders can show short labels the radio would not.
