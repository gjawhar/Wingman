#!/usr/bin/env python3
"""Copy width check for the Flight Count family (Flight Count, Wingman).

Estimates how wide a string is on an Ethos radio and compares it with the room
the screen gives it. Pure Python 3, no dependencies; widths come from
copy_widths.json beside this file.

  python3 tools/copy_width.py "Counted this power-up" --font xs --room 116
  python3 tools/copy_width.py --file copy/width-checks.csv      (exit 1 if any string is over)
  python3 tools/copy_width.py --fonts                           (list font names)
  python3 tools/copy_width.py --selftest                        (CI: planted over row must fail, real file must pass)

Exit codes: 0 = no string over its room (fits, tight and known findings only);
1 = at least one string over its room without a "known" note.

Fonts: xs xsb s sb std b l lb xl xxl form dialog  (xsb/sb/b/lb = bold; form = settings
rows; dialog = Ethos pop-up, assumed equal to form).
Result: fits = at most 90% of the room; tight = 90-100% (confirm on firmware); over = wider.
The CSV needs the columns id, slot, font, example, room. A row with a "known" note
(an accepted finding) is reported as known and does not fail the run.
Accuracy: within about 8 px of lcd.getTextSize on Ethos 26.2.1 (X20RS simulator, QA 2026-12-21);
settings-form and dialog widths are not yet checked on firmware; X14 fonts run taller and wider.
"""
import csv, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = json.load(open(os.path.join(HERE, "copy_widths.json"), encoding="utf-8"))["fonts"]

def width(font, text):
    w = FONTS[font.lower()]["w"]
    avg = w["n"]                       # unknown glyphs count as an "n"
    return round(sum(w.get(c, avg) for c in text))

def verdict(px, room):
    r = px / room
    return ("fits" if r <= 0.9 else "tight" if r <= 1.0 else "over"), round(r * 100)

def selftest():
    """CI self-test: the planted file must fail (exit 1), the real file must pass (exit 0)."""
    planted = os.path.join(HERE, "selftest-width-checks.csv")
    real = os.path.join(os.path.dirname(HERE), "width-checks.csv")
    a = main(["--file", planted]); b = main(["--file", real]) if os.path.exists(real) else 0
    ok = a == 1 and b == 0 and 140 <= width("xs", "Counted this power-up") <= 155   # firmware 26.2.1: 146
    print("SELFTEST", "PASS" if ok else "FAIL", f"(planted exit {a}, expect 1; real exit {b}, expect 0)")
    return 0 if ok else 1

def main(argv):
    if "--selftest" in argv:
        return selftest()
    if "--fonts" in argv:
        print(" ".join(FONTS)); return 0
    if "--file" in argv:
        path = argv[argv.index("--file") + 1]
        worst = 0
        rows = list(csv.DictReader(open(path, encoding="utf-8")))
        for r in rows:
            px = width(r["font"], r["example"]); room = float(r["room"])
            res, pct = verdict(px, room)
            known = (r.get("known") or "").strip()
            if res == "over" and known:
                res = "known"                  # an accepted finding, listed but not failing
            worst = max(worst, {"fits": 0, "tight": 1, "known": 1, "over": 2}[res])
            if res != "fits" or "-v" in argv:
                print(f'{res:5} {pct:4}%  {r["id"]:5} {r["slot"]:<22} {r["font"]:>6} {px:4}/{room:<5.0f} {r["example"]}')
        print(f"{len(rows)} checks; exit {1 if worst == 2 else 0}")
        return 1 if worst == 2 else 0
    args = [a for a in argv if not a.startswith("--")]
    font = argv[argv.index("--font") + 1] if "--font" in argv else "s"
    room = float(argv[argv.index("--room") + 1]) if "--room" in argv else None
    for t in args:
        if t in (font, str(room).rstrip("0").rstrip("."), argv[argv.index("--room") + 1] if room else None):
            continue
        px = width(font, t)
        if room:
            res, pct = verdict(px, room); print(f"{res} {pct}%  {px}/{room:.0f} px  {t}")
        else:
            print(f"{px} px  {t}")
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
