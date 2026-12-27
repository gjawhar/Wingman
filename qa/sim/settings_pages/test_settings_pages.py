"""Trial: a short settings page with "More" on real firmware (idea 10). Not a Wingman check."""
from ethos_test import EthosBaseTest

WORDS = ("Configure widget", "Configure", "Widget settings", "Settings", "Edit widget")


class SettingsPages(EthosBaseTest):
    TITLE = "Short settings page and More"

    def steps(self):
        return [self.open_settings, self.groups, self.panel, self.fold_again]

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

    def groups(self):
        """The folded groups sit under the front rows"""
        self.scroll_to_text("Plane")
        self.wait(1)
        low = self.said("scrolled to the groups")
        self.screenshot("sp-2-more")
        if "cylinder 1" in low:
            self.fail("the groups are not folded")

    def panel(self):
        """A folded group opens in place"""
        self.touch_text("Sensors")
        self.wait(1.5)
        low = self.said("after Sensors")
        self.screenshot("sp-3-group")
        if "cylinder 1" not in low:
            self.scroll_to_text("Cylinder 1 temp")
            self.screenshot("sp-3-group")

    def fold_again(self):
        """The same tap folds it again"""
        self.scroll_to_text("Sensors")
        self.touch_text("Sensors")
        self.wait(1.5)
        low = self.said("after Sensors again")
        self.screenshot("sp-4-back")
        if "cylinder 1" in low:
            self.fail("the group did not fold")
