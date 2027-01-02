## Flight Count

Flight Count counts your flights on any model. It is Flight Counter 2 as its own app: the same counter, screens and settings, with no assistant.

Pick any switch, switch position, logic switch or function switch as the trigger. A flight counts when it turns on and stays on for the trigger delay you set (0 = count at once); while it waits, the widget shows the seconds left and a filling bar. The widget shows **Today** (the big green number), **Lifetime** ("incl. 250 earlier" when you entered earlier flights), this month, this year, a 12-month chart, the last flight time and a status line such as "Flight 254 logged" or "Counted - power-cycle to count again". Counts follow a renamed model, a copied model starts at zero, and a storage glitch cannot zero them.

### Flight Count and Wingman

- **Same counts.** Both apps keep flights in `scripts/FlightCountData`, one history per model. A model shows the same Today and Lifetime in either app, and neither app ever deletes that folder.
- **Install side by side.** Flight Count lives in `scripts/FlightCount4` and shows as "Flight Count" in the widget list; Wingman stays in `scripts/Wingman`. Installing one changes nothing in the other.
- **One app per model for now.** If both are on the same model, one flight can be counted twice. Use Flight Count on counter-only models and Wingman on gas planes with telemetry.
- **Moving a model to Flight Count.** Add the Flight Count widget, then pick the trigger switch, trigger delay and one count per power cycle again (Ethos keeps those per app). Your counts and "Flights before Flight Counter" carry over.

### Settings

| Row on the radio | What it does |
|---|---|
| Trigger switch | The switch that counts a flight |
| Trigger delay | How long the switch must stay on before the flight counts |
| One count per power cycle | At most one flight per radio power-up (On by default) |
| Flights before Flight Counter | Flights flown before you started counting; added to Lifetime only |
| Border | A thin frame around the widget |
| Undo last flight | Removes the last flight, named by number and time, when you leave Settings |
| Erase this model's flights | Clears this model's count when you leave Settings |
| Version | Shows "Flight Count 4.0.0" |

Settings are the same on every Flight Count widget of a model.

### Installation

Download `FlightCount-v4.0.0.zip` from Releases (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `FlightCount4` folder into the radio's `scripts` folder so the path is `scripts/FlightCount4/main.lua`. Restart the radio afterwards.
