"""Wingman 4.6's settings page on real firmware (QA, OCR-driven).

Opens the widget's settings through the real Ethos form, checks the six front rows, that the
rows Gihad dropped (2026-12-27) are gone, and that the groups Sensors and Flight history are
folded, open on a tap and hold their rows; then back to the home screen.
Copied into ethos-tools/simulation/tests/ by qa/sim/run_sim.sh:
    python3 tests/run_tests.py --port 8765 wingman_settings4
Every step prints the texts it read, so a failure shows where the path broke. The upgrade
test uses open_settings on the older versions too, so it knows their rows as well.
"""
from ethos_test import EthosBaseTest

OPEN_WORDS = ("Configure widget", "Configure", "Widget settings", "Settings", "Edit widget")
# the 4.0 Report's no-sensors hint says "Pick them in the widget's settings": not a menu entry
FRONT = ("Count a flight when", "After it stays on for", "Ignition switch", "Flight screen timer",
         "Temperature alarm", "Voltage alarm")
GONE = ("compare planes", "undo last flight", "border", "engine name", "propeller", "tuning", "one count per power",
        "find sensors", "flight screen layout", "yellow at", "red at", "low idle", "plane power", "limit")
NOT_MENU = ("widget's settings", "configure screens")


class WingmanSettings4(EthosBaseTest):
    TITLE = "Wingman settings: front rows and the two groups"

    def steps(self):
        return [self.home, self.open_settings, self.front_rows, self.groups, self.leave, self.report_home]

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
                 "one count per power", "voltage limit", "count a flight when", "flight screen timer")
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

    def front_rows(self):
        """4.6.0: the six rows used most come first, in plain words; what went is gone"""
        seen, missing = [], []
        for label in FRONT:
            if not self.find_row(label, tries=6):
                missing.append(label)
            seen += self.said("front row %s" % label, strict=True)
        self.screenshot("s4-03-front-rows")
        if missing:
            self.fail("rows not found: " + ", ".join(missing))
        self.none_gone(seen)

    def none_gone(self, texts):
        low = " | ".join(texts).lower()
        left = [g for g in GONE if g in low]
        if left:
            self.fail("still on the settings page: " + ", ".join(left))

    def folded(self, group, inside):
        """The group's name is there and its rows are not; a tap opens it, another folds it"""
        if not self.find_row(group):
            self.fail("group not found: " + group)
        if self.find_text(inside, timeout=1, required=False):
            self.fail("%s is open before it was tapped" % group)
        self.touch_text(group)
        self.wait(1.5)
        if not self.find_row(inside, tries=8):
            self.fail("%s: no \"%s\" row after the tap" % (group, inside))

    def groups(self):
        """Sensors and Flight history are folded, open in place on a tap, and hold their rows"""
        self.folded("Flight history", "Delete all flights")
        self.screenshot("s4-04-flight-history")
        if not self.find_row("Flights before Wingman", tries=2):
            self.fail("Flights before Wingman not found")
        if not self.find_row("Version", tries=6):
            self.fail("the Version row cannot be reached")
        self.to_top()
        self.folded("Sensors", "Cylinder 1 temp")
        self.screenshot("s4-05-sensors")
        seen = []
        for label in ("Fuel sensor", "Tank size"):
            if not self.find_row(label):
                self.fail("row not found in Sensors: " + label)
            seen += self.said("Sensors, " + label, strict=True)
        self.screenshot("s4-05b-sensors-end")
        self.none_gone(seen)

    def to_top(self, tries=12):
        w, h = self.display[0] or 800, self.display[1] or 480
        for _ in range(tries):
            if self.find_text(FRONT[0], timeout=1, required=False):
                return
            self.swipe(w // 2, h * 45 // 100, w // 2, h * 75 // 100)
            self.wait(1)

    def leave(self):
        """RTN out of the settings to the home screen"""
        for i in range(5):
            self.press("RTN")
            self.wait(1.5)
            low = " ".join(self.said("closing %d" % i)).lower()
            # a settings page scrolled down shows none of the front rows: its header, or a sensor row
            here = self.in_settings([low]) or any(m in low for m in ("widget ethos", "ethos widget", "tank size", "fuel sensor", "cylinder 2 temp"))
            if not here and not any(m in low for m in ("configure screens", "layout", "flight history")):
                return
        self.fail("settings did not close")

    def report_home(self):
        """The home screen again, with no error"""
        self.reset_backlight_timer()
        self.screenshot("s4-06-report-home")
        self.said("report home", strict=True)
