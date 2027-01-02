# Use case template

**<ID> <Verb-first title in the pilot's words>** · <Shared | app tag> · <Keep | Change | Drop | New> · <Draft | Approved date>

As a pilot flying <plane or situation>, I want <capability>, so that <outcome>.

Why a change (Change, Drop or New only): <reason, evidence link, cost; link the change proposal>.

1. Given <starting state>, when <event>, then <observable result, with exact words in quotes and colour if any>.
2. ...

Screens and states: <screens, slot sizes, layouts, states>.
Edge cases: <each one, then "resolved:" and its behaviour>.

Traceability (QA fills): <criterion id -> harness test, simulator macro or field check>.

Filled example: ../examples/S-28.md

## Rules
- IDs: S-nn shared, W-nn Plane health (today's Wingman), F-nn Flight Count only; later apps get their own letter. Never reuse an id; a dropped use case keeps its id marked Drop.
- Criterion ids are <ID>.<n> (S-01.3). QA traces each one to a harness test, a simulator run or a field check.
- Quoted words are approved wording; new words are marked (new) for copywriting.
- One behaviour per criterion; numbers with units; no "should".
