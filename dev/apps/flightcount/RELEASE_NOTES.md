# Flight Count 4.0.0

Flight Count is Flight Counter 2 as its own app: the same counter, the same screens and the same settings, now sharing its counts with Wingman.

- **The same counter.** Pick any switch, logic switch or function switch. A flight counts when it turns on and stays on for the delay you set. The widget shows Today, Lifetime, this month, this year and a 12-month chart, and every slot size works as before.
- **One history per model, shared with Wingman.** Flight Count keeps its flights in the same `FlightCountData` folder as Wingman. A model shows the same counts in either app.
- **Installs beside Wingman.** Flight Count has its own folder (`scripts/FlightCount4`) and appears as "Flight Count" in the widget list. Installing it changes nothing on your Wingman widgets.
- **Use one app per model for now.** If Flight Count and Wingman are both on the same model, one flight can be counted twice. Put Flight Count on your counter-only models and keep Wingman on your gas planes.

Moving a model from Wingman or Flight Counter 2 to Flight Count: add the Flight Count widget and pick the trigger switch, delay and one count per power cycle again. Your counts and "Flights before Flight Counter" carry over. Your flight counts in `FlightCountData` are kept.

Install: download `FlightCount-v4.0.0.zip` below (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `FlightCount4` folder into the radio's `scripts` folder so the path is `scripts/FlightCount4/main.lua`. Restart the radio afterwards.
