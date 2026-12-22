"""Wingman 4.x settings form and the Compare screen on real firmware (QA, OCR-driven).

Plane health is always on in 4.x (W-01), so there is no assistant switch to turn on.
This test opens the widget's settings through the real Ethos form, checks the Plane rows
(Engine, Propeller diameter, Compare planes), presses "Compare planes" (W-24), goes back
and screenshots the Compare screen, turns the wheel to the next two sides, then returns
to the Report home. Copied into ethos-tools/simulation/tests/ by qa/sim/run_sim.sh:
    python3 tests/run_tests.py --port 8765 wingman_settings4
Every step prints the texts it read, so a failure shows where the path broke.
"""
import re

from ethos_test import EthosBaseTest

OPEN_WORDS = ("Configure widget", "Configure", "Widget settings", "Settings", "Edit widget")
# the 4.0 Report's no-sensors hint says "Pick them in the widget's settings": not a menu entry
NOT_MENU = ("widget's settings", "configure screens")


class WingmanSettings4(EthosBaseTest):
    TITLE = "Wingman 4.x settings, Plane rows, Compare screen"

    def steps(self):
        return [self.home, self.open_settings, self.plane_rows, self.prop_step, self.compare, self.report_home]

    def said(self, where, strict=False):
        texts = [t.text for t in self.read_screen()]
        print("QA OCR %s: %s" % (where, " | ".join(texts)[:700]))
        if strict and any("error" in t.lower() for t in texts):
            self.fail("an error on screen at %s: %s" % (where, " | ".join(t for t in texts if "error" in t.lower())[:300]))
        return texts

    def home(self):
        """Home screen with the widget (the Report)"""
        self.reset_backlight_timer()
        self.screenshot("s4-01-home")
        self.said("home", strict=True)

    def in_settings(self, texts):
        low = [t.lower() for t in texts]
        marks = ("ignition switch", "live screen switch", "temperature limit", "trigger delay",
                 "one count per power", "voltage limit")
        return any(m in t for t in low for m in marks)

    def try_words(self, where):
        texts = self.said(where)
        for word in OPEN_WORDS:
            if any(word.lower() in t.lower() and not any(n in t.lower() for n in NOT_MENU) for t in texts):
                self.touch_text(word)
                self.wait(1.5)
                return self.said(where + " -> " + word)
        return texts

    def open_settings(self):
        """Open the widget's settings: the known Ethos paths in turn, OCR after each"""
        w, h = self.display[0] or 800, self.display[1] or 480
        attempts = [
            ("screens tab then widget", lambda: (self.touch(w * 362 // 800, h * 444 // 480),
                                                 self.wait(1.5), self.said("screens tab"),
                                                 self.touch(w // 2, h // 2))),
            ("screens tab then long touch widget", lambda: (self.touch(w * 362 // 800, h * 444 // 480),
                                                            self.wait(1.5), self.touch(w // 2, h // 2, ms=1200))),
            ("long touch", lambda: self.touch(w // 2, h // 2, ms=1200)),
        ]
        for i, (name, act) in enumerate(attempts, 1):
            act()
            self.wait(1.2)
            texts = self.try_words("try %d %s" % (i, name))
            if not self.in_settings(texts):
                texts = self.try_words("try %d %s, second menu" % (i, name))
            if self.in_settings(texts):
                print("QA OCR settings reached by: %s" % name)
                self.screenshot("s4-02-settings")
                return
            self.go_home()
            self.wait(1)
        self.screenshot("s4-02-settings")
        self.fail("settings form not reached by any path")

    def find_row(self, label, tries=16):
        w, h = self.display[0] or 800, self.display[1] or 480
        for _ in range(tries):
            found = self.find_text(label, timeout=1, required=False)
            if found:
                return found
            self.swipe(w // 2, h * 75 // 100, w // 2, h * 45 // 100)
            self.wait(1.2)
        return None

    def plane_rows(self):
        """The Plane rows are on the form: Engine, Propeller diameter, Compare planes"""
        missing = []
        for label in ("Engine", "Propeller diameter", "Compare planes"):
            if not self.find_row(label):
                missing.append(label)
            print("QA OCR row %s: %s" % (label, "found" if label not in missing else "MISSING"))
        self.screenshot("s4-03-plane-rows")
        if missing:
            self.fail("rows not found: " + ", ".join(missing))

    @staticmethod
    def number(text):
        m = re.search(r"\d+(?:[.,]\d+)?", text or "")
        return float(m.group(0).replace(",", ".")) if m else None

    def prop_step(self):
        """Propeller diameter and pitch step 0.5 in per wheel click (Gihad, 2026-12-22): +1, +1, -2, ENTER"""
        problems = []
        for label in ("Propeller diameter", "Propeller pitch"):
            lab = self.find_row(label)
            if not lab:
                problems.append(label + ": row not found")
                continue
            self.read_screen()
            val = self._value_element(lab)
            v0 = self.number(val.text if val else None)
            if val is None or v0 is None:
                problems.append("%s: no value read (%s)" % (label, val.text if val else None))
                continue
            self.touch(*val.center)        # opens the number for editing
            self.wait(1)
            seen = [v0]
            for n in (1, 1, -2):
                self.turn_rotary_encoder(n)
                self.wait(1.2)
                seen.append(self.number(self.value_of(label, timeout=2)))
            self.press("ENTER")
            self.wait(1)
            seen.append(self.number(self.value_of(label, timeout=2)))
            print("QA OCR %s steps: %s" % (label, " -> ".join(str(v) for v in seen)))
            self.screenshot("s4-03b-%s" % label.split()[-1])
            want = [v0, v0 + 0.5, v0 + 1.0, v0, v0]
            if any(v is None or abs(v - w) > 0.01 for v, w in zip(seen, want)):
                problems.append("%s: read %s, want %s" % (label, seen, want))
        if problems:
            self.fail("half-inch steps: " + "; ".join(problems))

    def compare(self):
        """Compare planes -> back to the home screen: the Compare screen, then two more sides"""
        self.touch_text("Compare planes")
        self.wait(1.5)
        self.back()                       # out of the widget form: "Configure screens"
        self.wait(1.5)
        # settings were opened from the screens tab: RTN until the home screen, checking each
        # time (an RTN at home would close Compare)
        for i in range(4):
            texts = self.said("after settings %d" % i)
            low = " ".join(texts).lower()
            if not any(m in low for m in ("configure screens", "layout")):
                break
            self.press("RTN")
            self.wait(1.5)
        self.wait(5)                      # the files are read in slices across wakeups
        self.reset_backlight_timer()
        self.screenshot("s4-04-compare")
        self.said("compare side 1", strict=True)
        for n in (1, 2, 3, 4):
            self.turn_rotary_encoder(1)
            self.wait(6)
            self.reset_backlight_timer()
            self.screenshot("s4-05-compare-next%d" % n)
            self.said("compare side %d" % (n + 1), strict=True)
        # the other way to pick the next side: a tap on the right half of the right box
        w, h = self.display[0] or 800, self.display[1] or 480
        for n in (1, 2, 3):
            self.touch(w * 600 // 800, h * 110 // 480)
            self.wait(6)
            self.reset_backlight_timer()
            self.screenshot("s4-06-compare-tap%d" % n)
            self.said("compare tap %d" % n, strict=True)
        # focus check: the wheel again now that the widget has been touched
        for n in (1, 2):
            self.turn_rotary_encoder(1)
            self.wait(6)
            self.reset_backlight_timer()
            self.screenshot("s4-07-compare-wheel-after-tap%d" % n)
            self.said("compare wheel after tap %d" % n, strict=True)

    def report_home(self):
        """RTN: back to the Report"""
        self.press("RTN")
        self.wait(2)
        self.reset_backlight_timer()
        self.screenshot("s4-06-report-home")
        self.said("report home", strict=True)
