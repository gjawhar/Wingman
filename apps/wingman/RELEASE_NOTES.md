# Wingman 4.6.1

The receiver voltage now warns later, and in three steps instead of two.

With the voltage alarm at 7.2 V:

| On screen | Before (4.6.0) | Now |
| --- | --- | --- |
| 7.5 V | Yellow, Low | No warning |
| 7.4 V | Yellow, Low | Yellow, **Low** |
| 7.3 V | Red, Critical | Red, **Very low** |
| 7.2 V or less | Red, Critical | Red, **Critical** |

- **The steps follow your voltage alarm.** Low is 0.2 V above it, Very low 0.1 V above it, and Critical is the alarm itself.
- **The levels go by the number on the screen.** A color still waits 2 seconds before it comes. When the voltage recovers, the color goes within about 10 seconds, so a reading on the edge doesn't blink.
- **The spoken alarm is unchanged.** It still speaks after 3 seconds below your alarm.

Your flight counts, flight history and settings are kept.

If you are coming from Wingman 3, read [what changed in 4.6.0](https://github.com/gjawhar/Wingman/releases/tag/wingman-v4.6.0) first.

Checked in FrSky's simulator on Ethos 26.2.1 (X20RS and X20S). 4.6.0, which this is built on, was flown on an X20RS with Ethos 1.6.6.

**Install:** download `Wingman-v4.6.1.zip` below (not "Source code"). Install it with FrSky Suite 2.0+, or unzip it and copy the `Wingman` folder into the radio's `scripts` folder so the path is `scripts/Wingman/main.lua`. Restart the radio afterwards.
