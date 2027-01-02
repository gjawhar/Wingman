# Keys, wheel and touch

Every view answers the wheel, Enter, Return and touch. The widget reports a key as handled only when it did something with it; everything else goes back to Ethos, so long presses, page switching and the widget menu keep working.

## Per view (3.1.0)

| View | Wheel | Enter | Return | Tap (on touch end) |
| --- | --- | --- | --- | --- |
| Counter page (Flight Count home) | left to Ethos | left to Ethos | left to Ethos | nothing |
| Report home (Plane health) | moves the highlight down the rows, then onto the count tile, wrapping | opens the highlighted row's detail, or the count page | left to Ethos (leaves the widget) | a row: its detail; the count tile: the count page |
| Count page | left to Ethos | back to the report | back to the report | Flight report button: back to the report |
| Detail | moves between Next change and Back | presses the highlighted button | back to the report | a button: presses it |
| Live | left to Ethos | leaves Live until the switch is cycled | same as Enter | anywhere: same as Enter |
| Pop-up (Ethos dialog) | moves between the three buttons | presses the highlighted button (Keep watching is the default) | Ethos closes it as Keep watching | a button; a tap outside does nothing |
| Settings | Ethos form | | | |

## Rules

- **Taps act on touch end only.** Ethos sends the start event twice.
- **Hit areas grow 4 px** around buttons and tiles (`x - 4 .. x + w + 4`).
- **Focus is visible.** Ethos sends keys only to a widget that has focus. A focused tile or button gets the 2 px `acc` ring; a focused table row gets the `tile` fill. Row highlight shows only while the widget has focus, so at rest the report is a plain home page.
- **Ethos drops focus** on every Return and after about 10 s idle; a view must make sense when focus is lost.
- **No code page switching.** Ethos has no openPage: Live and Show details act on widgets on the visible page; others are waiting when the pilot pages there.
- **Function switches (FS1-FS4)** are the pilot's switches (a trigger can be FS1). Family apps never capture FS key events and never draw FS key hints.
- **Return on home is Ethos's.** A home view never consumes Return.
- **Dialogs** are standard Ethos dialogs; they do not close on a tap outside, so a stray touch can't dismiss one unseen.
