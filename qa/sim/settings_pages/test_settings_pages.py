"""Trial: a short settings page with "More" on real firmware (idea 10). Not a Wingman check."""
from ethos_test import EthosBaseTest

WORDS = ("Configure widget", "Configure", "Widget settings", "Settings", "Edit widget")


class SettingsPages(EthosBaseTest):
    TITLE = "Short settings page and More"

    def steps(self):
        return [self.open_settings, self.to_more, self.panel, self.back_row, self.rtn_from_more]

    def said(self, where):
        texts = [t.text for t in self.read_screen()]
        print("QA OCR %s: %s" % (where, " | ".join(texts)[:600]))
        return " | ".join(texts).lower()

    def try_words(self, where):
        low = self.said(where)
        for word in WORDS:
            if word.lower() in low and "configure screens" not in low.replace(word.lower(), "", 1)[:0]:
                self.touch_text(word)
                self.wait(1.5)
                return self.said(where + " -> " + word)
        return low

    def open_settings(self):
        self.reset_backlight_timer()
        for name, act in (("tab", lambda: (self.touch(362, 444), self.wait(1.5), self.touch(400, 240))),
                          ("tab long", lambda: (self.touch(362, 444), self.wait(1.5), self.touch(400, 240, ms=1200))),
                          ("long", lambda: self.touch(400, 240, ms=1200))):
            act()
            self.wait(1.2)
            low = self.said(name)
            if "ignition switch" not in low:
                low = self.try_words(name)
            if "ignition switch" not in low:
                low = self.try_words(name + " second")
            if "ignition switch" in low:
                self.screenshot("sp-1-front")
                return
            self.go_home()
            self.wait(1)
        self.fail("settings not reached")

    def to_more(self):
        """More opens the second page"""
        self.scroll_to_text("Everything else")
        self.wait(1)
        self.said("scrolled")
        self.touch_text("More")
        self.wait(2)
        low = self.said("after More")
        if "sensors" not in low:
            self.wait(4)
            low = self.said("after More, later")
        self.screenshot("sp-2-more")
        if "sensors" not in low:
            self.fail("More did not open")

    def panel(self):
        """A folded group opens in place"""
        self.touch_text("Sensors")
        self.wait(1.5)
        low = self.said("after Sensors")
        self.screenshot("sp-3-group")
        if "cylinder 1" not in low:
            self.fail("the group did not unfold")

    def back_row(self):
        """Back returns to the front page"""
        self.touch_text("Back")
        self.wait(2)
        low = self.said("after Back")
        self.screenshot("sp-4-back")
        if "ignition switch" not in low:
            self.fail("Back did not return")

    def rtn_from_more(self):
        """What the radio's own return key does on the second page"""
        self.scroll_to_text("Everything else")
        self.touch_text("More")
        self.wait(2)
        self.said("on More again")
        self.press("RTN")
        self.wait(2)
        self.said("after RTN on More")
        self.screenshot("sp-5-rtn")
