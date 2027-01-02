"""Turns Wingman's assistant on through the real Ethos settings form, then screenshots
the Report home (QA, FrSky ethos-tools test framework, OCR-driven).

Copied into ethos-tools/simulation/tests/ by qa/sim/run_sim.sh and run against the
simulator it already serves:  python3 tests/run_tests.py --port 8765 wingman_assistant
Every step prints the texts it read, so a failure shows where the path broke.
"""
from ethos_test import EthosBaseTest

OPEN_WORDS = ("Configure widget", "Configure", "Widget settings", "Settings", "Edit widget")


class WingmanAssistant(EthosBaseTest):
    TITLE = "Wingman assistant on, Report home"

    def steps(self):
        return [self.home, self.open_settings, self.assistant_on, self.report_home]

    def said(self, where):
        texts = [t.text for t in self.read_screen()]
        print("QA OCR %s: %s" % (where, " | ".join(texts)[:600]))
        print("QA OCR short %s: %s" % (where, " | ".join(t for t in texts if len(t) > 3 and not t.isdigit())[:110]))
        return texts

    def home(self):
        """Home screen with the widget"""
        self.reset_backlight_timer()
        self.screenshot("ocr-01-home")
        self.said("home")

    def in_settings(self, texts):
        """The settings form: its own rows shown, the counter page gone ("No trigger switch"
        on the counter page also says "trigger", so that word alone proves nothing)."""
        low = [t.lower() for t in texts]
        marks = ("trigger delay", "one count per power", "flights before flight counter", "wingman assistant",
                 "same on every widget")
        rows = any(m in t for t in low for m in marks)
        return rows and not any("flights per month" in t for t in low)

    def try_words(self, where):
        texts = self.said(where)
        for word in OPEN_WORDS:
            if any(word.lower() in t.lower() and not t.lower().startswith("configure screens")
                   for t in texts):
                self.touch_text(word)
                self.wait(1.5)
                return self.said(where + " -> " + word)
        return texts

    def open_settings(self):
        """Open the widget's settings: try the known Ethos paths in turn, OCR after each"""
        w, h = self.display[0] or 800, self.display[1] or 480
        attempts = [
            ("long touch", lambda: self.touch(w // 2, h // 2, ms=1200)),
            ("touch then long ENTER", lambda: (self.touch(w // 2, h // 2), self.wait(0.5),
                                               self.press("ENTER", ms=800))),
            ("long ENTER", lambda: self.press("ENTER", ms=800)),
            ("screens tab", lambda: self.touch(w * 362 // 800, h * 444 // 480)),
            ("screens tab then widget", lambda: (self.touch(w * 362 // 800, h * 444 // 480),
                                                 self.wait(1.5), self.said("screens tab (again)"),
                                                 self.touch(w // 2, h // 2))),
            ("screens tab then long touch widget", lambda: (self.touch(w * 362 // 800, h * 444 // 480),
                                                            self.wait(1.5), self.touch(w // 2, h // 2, ms=1200))),
        ]
        for i, (name, act) in enumerate(attempts, 1):
            act()
            self.wait(1.2)
            self.screenshot("ocr-02-try%d" % i)
            texts = self.try_words("try %d %s" % (i, name))
            if not self.in_settings(texts):
                texts = self.try_words("try %d %s, second menu" % (i, name))
            if self.in_settings(texts):
                print("QA OCR settings reached by: %s" % name)
                self.screenshot("ocr-03-settings")
                return
            self.go_home()
            self.wait(1)
        self.screenshot("ocr-03-settings")
        self.fail("settings form not reached by any path")

    def find_row(self, label, tries=14):
        w, h = self.display[0] or 800, self.display[1] or 480
        for _ in range(tries):
            found = self.find_text(label, timeout=1, required=False)
            if found:
                return found
            self.swipe(w // 2, h * 75 // 100, w // 2, h * 45 // 100)
            self.wait(1.2)
        return None

    def assistant_on(self):
        """Wingman assistant: ON (slow swipes: a fast scroll is still moving when OCR reads it).
        Turning it on rebuilds the form, and on 26.2.1 the page jumps back to the top, so the
        switch is looked for again before its state is read. Never a blind touch."""
        found = self.find_row("Wingman assistant")
        self.screenshot("ocr-04-assistant-row")
        self.said("assistant row")
        if not found:
            self.fail('No "Wingman assistant" row after 14 swipes')
        try:
            self.set_toggle("Wingman assistant", True)
        except Exception as e:
            print("QA OCR set_toggle: %s; looking for the row again" % e)
            self.wait(1)
            if not self.find_row("Wingman assistant"):
                self.fail('The "Wingman assistant" row is gone after the touch')
            state, _ = self.toggle_is_on("Wingman assistant")
            print("QA OCR assistant switch after the rebuild: %s" % ("ON" if state else "OFF"))
            if not state:
                self.set_toggle("Wingman assistant", True)
        self.wait(1.5)
        self.screenshot("ocr-05-assistant-on")
        self.said("assistant on")

    def report_home(self):
        """Back to the home screen: the Report"""
        self.back()
        self.wait(3)
        self.reset_backlight_timer()
        self.screenshot("ocr-06-report-home")
        self.said("report home")
