# Design playbook: gate 1 and the snapshot review

How design turns approved use cases into an approved mockup, and how it checks the build against the mockup afterwards. Process rules (roles, gates, Gihad approves use cases and mockups, no code before an approved mockup) are the project's process.md; this page is design's part of it.

## Gate 1 SOP: approved use cases to approved mockup

**Input:** use cases Gihad approved, with ids (S-xx, W-xx), each naming its screens and states, and the current wording guide.
**Output:** one mockup page in this design system (or a page from the mockup template) and one decision for Gihad.
**Turnaround target:** a Keep screen (redraw of today) the same session; a Change screen's first mockup within 4 hours of use-case approval; each revision within 2 hours of feedback. If a target slips, say so in the thread with the new time.

1. **List what changes.** From each use case, list the screens and states it touches (screens.md). A Keep use case with no screen change needs no mockup: note "no screen change" on the use case.
2. **Pick the slots** from the slot-size matrix. Always 784x294 and 800x480, both themes. Smaller slots if the screen draws there.
3. **Start from the template.** Copy the nearest 3.1.0 screen from `EthosDS.screens` into the mockup template; change only what the use case changes. Use tokens, components and fonts from this system; anything new (a component, a size, a colour) is called out as an addition to the system.
4. **Use worst-case data.** Longest model name, 4-digit counts, every row present, the longest status word ("Not enough data"), both one- and two-cylinder variants, empty and unreadable states, °C as well as °F.
5. **Words.** Use approved wording from the wording guide. Any new or changed string is marked as a placeholder and sent to copywriting with its slot and font, so its width check happens before Gihad sees it.
6. **Self-check** with the mockup checklist below; fix before showing anyone.
7. **Review.** Post the mockup link in the thread, then put one decision card in front of Gihad: approve, or change (with the one question that matters). Show the 3.1.0 render beside every redrawn screen.
8. **Record.** When approved: the mockup's version, the use-case ids it covers, and the fixtures used go on the use cases and in the build brief. Build implements from that version.

### Mockup checklist

- [ ] Tokens only: no colour, size or radius outside this system (or called out as an addition)
- [ ] Every status colour has its word beside it
- [ ] Fits at 784x294 and 800x480, both themes; smaller slots if drawn there
- [ ] Numbers use their size list and fit at the smallest fallback
- [ ] Worst-case strings fit or are cut the way 3.1.0 cuts them (".." at the end)
- [ ] Every state drawn: empty, loading, unreadable (dashes), learning, error
- [ ] Focus states drawn for every selectable thing; wheel order written down
- [ ] Every action reachable by wheel + Enter and by tap; Return behaviour stated
- [ ] Paint budget notes: no circles, plot segments at most 150, text draws counted for the busiest state
- [ ] Nothing in 3.1.0 moved that the use cases don't ask to move

## Mockup template

`/mnt/project-files/team/design/mockup-template.html` (and `design/mockup-template.html` on the prep/design branch): a page that loads the renderer, draws a new screen function at both sizes and both themes, and shows the matching 3.1.0 render beside it. Copy it, rename it after the use case, edit the `draw` function.

## Render-snapshot review (after build)

Design signs off when the built screen matches the approved mockup. Inputs from QA: render-harness SVGs (`python3 harness/render.py`) and Ethos simulator screenshots for every slot and theme in the mockup.

- [ ] Every screen and state in the mockup has a harness render and a simulator screenshot
- [ ] Same layout as the mockup: positions within 2 px, same fonts, same order
- [ ] Same words (copywriting has signed the strings)
- [ ] Same colour roles: status colours only beside their words, dark and light both
- [ ] No truncation the mockup does not show; long strings cut with ".."
- [ ] Focus ring and row highlight appear only with focus
- [ ] Taps hit the drawn targets (QA's touch script)
- [ ] Nothing changed on screens the use cases did not touch (compare with the 3.1.0 reference renders)
- [ ] Paint instruction count for the busiest state is within the budget QA reports

Result goes on the PR as "Design: snapshots match mockup vN" with any differences listed, or a block with the screenshot and the fix wanted.
