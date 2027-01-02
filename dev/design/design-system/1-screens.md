# Screen inventory

Every screen and state of 3.1.0, which app has it, the slots it draws at, and where its preview is. "Both" = Flight Count and Plane health.

| Screen | App | Slots | States drawn | Preview |
| --- | --- | --- | --- | --- |
| Counter page (full page) | Both (Plane health: the count page, opened from the count tile, with the Flight report button) | 784x294, 800x480 | idle, counting, just logged, counted this power-up, no trigger, unreadable log, install day with earlier flights, v1 pre-fill note | Flight Count standard / full screen; Plane health count page |
| Full width, half height | Both | 784x132-152 | idle, statuses; Plane health adds the result word at the right | Flight Count small slots |
| Half page | Both | 388x132-152 | idle with 12-month strip, counting, no trigger, unreadable | Flight Count small slots |
| Small, tiny | Both | about 256x95, 190x56 (estimated) | idle, counting, no trigger, read error | Flight Count small slots |
| Report home | Plane health | standard panel under 400 px tall; band at 400 px or taller | result all clear / N changes / learning / incomplete; wheel on a row; wheel on the count tile | Plane health report home |
| Metric detail | Plane health | fixed 784x294 geometry | flagged with timeline, older flight (no timeline), run-up and full-throttle explanations, Change 1 of 3 / Next change | Plane health detail |
| Live pre-flight | Plane health | fixed 784x294 geometry | two cylinders or one, voltage green / yellow / red, no data, learning run-up | Plane health live |
| Post-flight pop-up | Plane health | Ethos dialog, 540 px wide, over any screen | up to three changes, "and N more", limit reached | Plane health pop-up |
| Settings | Both (Plane health adds its section) | Ethos form | counter rows; Plane health rows; engine profile rows (W-20, proposal) | Not drawn: Ethos draws forms; rows and labels are the copywriting guide's |

Notes
- Brief v2 makes Plane health a full-page app. In 3.1.0 a Wingman widget in a smaller slot shows the counter with the result word; whether Plane health keeps that is a question for product management (Findings).
- The settings form is Ethos's own; design owns only row order and grouping, and the wording guide owns the labels.
