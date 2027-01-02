# MonthChart

Twelve monthly bars with rounded tops, this month in `acc`, past months in `bar`.

- Optional title ("Flights per month", `xs` label), values over bars (`xsb`), month letters (`xs`), first and last month names, and a dotted average line once all 12 months are logged.
- Months before logging began are blank, with a dotted start line and "250 earlier / logging started 9/26/26" in the blank area.
- Draws in three passes (bars, values, letters) to switch fonts three times, not per bar.
- Half-page strip: bars only, 26 px tall.
