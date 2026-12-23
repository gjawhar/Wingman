"""Wingman 4.1.1 lets settings, Compare and the Detail go when they are left (build,
2026-12-23). This drives each one twice through the real Ethos UI: settings opened twice,
Compare opened, left and opened again, and a Detail opened twice in a row. Any "error" on
screen fails it; run_sim.sh also fails on a Lua error in the log and notes the wm_unload rows.
    python3 tests/run_tests.py --port 8765 wingman_reopen
"""
from test_wingman_settings4 import WingmanSettings4


class WingmanReopen(WingmanSettings4):
    TITLE = "Settings, Compare and the Detail, each opened twice"

    def steps(self):
        return [self.home, self.open_settings, self.compare_once, self.leave_compare,
                self.open_settings, self.compare_again, self.leave_compare, self.detail_twice]

    def to_compare(self, tag):
        if not self.find_row("Compare planes"):
            self.fail("Compare planes not found (%s)" % tag)
        self.touch_text("Compare planes")
        self.wait(1.5)
        self.back()
        self.wait(1.5)
        for i in range(4):
            low = " ".join(self.said("%s after settings %d" % (tag, i))).lower()
            if not any(m in low for m in ("configure screens", "layout")):
                break
            self.press("RTN")
            self.wait(1.5)
        self.wait(6)                      # the files are read in slices across wakeups
        self.reset_backlight_timer()
        self.screenshot("r-%s" % tag)
        texts = self.said(tag, strict=True)
        if not any(m in " ".join(texts) for m in ("Median", "Difference", "Nothing to compare", "Fly another")):
            self.fail("Compare not shown (%s)" % tag)

    def compare_once(self):
        """Settings (first time) -> Compare planes -> Compare"""
        self.to_compare("compare-1")

    def compare_again(self):
        """Settings (second time) -> Compare planes -> Compare again"""
        self.to_compare("compare-2")

    def leave_compare(self):
        """RTN out of Compare, then wait past the 1 s let-go"""
        self.press("RTN")
        self.wait(4)
        self.reset_backlight_timer()
        self.said("after compare", strict=True)

    def detail_twice(self):
        """The Report (tap its tab on the strip), then a Detail opened twice"""
        if self.find_text("Report", timeout=2, required=False):
            self.touch_text("Report")
            self.wait(2)
        for n in (1, 2):
            self.turn_rotary_encoder(1)
            self.wait(1)
            self.press("ENTER")
            self.wait(4)
            self.reset_backlight_timer()
            self.screenshot("r-detail-%d" % n)
            self.said("detail %d" % n, strict=True)
            self.press("RTN")
            self.wait(4)
            self.said("after detail %d" % n, strict=True)
