# SOP: gate 0, from a need to approved use cases

Goal: a need becomes approved, testable use cases fast, without Gihad answering the same question twice.

## Turnaround targets

| Size | Example | Draft to Gihad | Approval ask |
|---|---|---|---|
| Small | A wording fix, one acceptance criterion, a bug in kept behaviour | Same session (under 1 hour) | One decision card |
| Medium | A new screen state, a setting, a change to one use case | Under 4 hours | A doc section + decision cards |
| Large | A new app, a new feature area (e.g. plane comparison) | Under 1 day | A doc: brief + use cases + decisions |

A bug in Keep behaviour needs no new use case: point QA at the failing criterion id and skip to build.

Proposed fast lane (open-questions.md A5, waiting for Gihad): a Keep use case that changes no screen skips the mockup approval; design signs off the render against the 3.1.0 snapshot.

## Steps

1. **Intake (10 min).** Write the need in one line in the pilot's words. Log its source in evidence-log.md. Check decision-log.md and not-doing.md first: if it was already decided, say so with the date and stop.
2. **Size and classify.** Small, medium or large. Keep (documents today), Change (alters a Keep use case: needs templates/change-proposal.md) or New.
3. **Read the evidence.** Code and docs for today's behaviour (the code wins), screenshots, diag.csv or SD logs if any, prior field notes.
4. **Draft.** Use templates/use-case.md. Every criterion is a Given/When/Then a harness or simulator can run. Name screens and states. List edge cases and resolve each one in the draft (Gihad wants them settled up front).
5. **Self-check (checklist below).** Then ask design, copy, build and QA in their threads for a 15-minute look only if the change touches their area.
6. **Ask Gihad.** One doc link, a 3-line summary, and a decision card per real choice, each with a recommendation. Keep working on the recommended option while he decides; nothing irreversible.
7. **Record.** His answers go to decision-log.md the same turn, and to project memory (product.md) if lasting. Mark the use cases Approved with the date.
8. **Hand off.** Tell design (mockup) and copywriting (words) in their threads with the use case ids and a worst-case fixture. QA gets the criterion ids for traceability. Every role pre-stages from the scope while earlier gates run (drill 2: copy's gate took 30 s that way). A role that receives a handoff while busy replies in one line with an estimated start time.

## Self-check before sending

- [ ] Every criterion is testable without a human judging it ("shows 'Short run-up' in grey", not "clear").
- [ ] Every quoted word is today's approved wording or marked as new for copywriting.
- [ ] Every Change says why, what it costs, and what happens to existing data and settings.
- [ ] Upgrade from the last release is covered (data, settings, widget key).
- [ ] Nothing imported from other widgets; nothing on hold slipped in.
- [ ] Works at every supported slot size and on Ethos 1.6 and 26 (or says which).
- [ ] Plain language; no code words in anything Gihad reads.

## Gate 0 at QA sign-off

PM checks every acceptance criterion in the release scope against QA's evidence and signs off, or names the failing ids.
