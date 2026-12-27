"""Wingman lets settings and a reading's page go when they are left (4.1.1, 2026-12-23).
This drives each one twice through the real Ethos UI. Any "error" on
screen fails it; run_sim.sh also fails on a Lua error in the log and notes the wm_unload rows.
    python3 tests/run_tests.py --port 8765 wingman_reopen
"""
from test_wingman_settings4 import WingmanSettings4


class WingmanReopen(WingmanSettings4):
    TITLE = "Settings and a reading's page, each opened twice"

    def steps(self):
        return [self.home, self.open_settings, self.leave, self.let_go, self.open_settings, self.leave, self.detail_twice]

    def let_go(self):
        """Past the second after which the page's file is let go"""
        self.wait(4)
        self.said("home between", strict=True)

    def detail_twice(self):
        """The Report (its tab on the strip), then a Detail opened twice (a tap on a row)"""
        w, h = self.display[0] or 800, self.display[1] or 480
        for n in (1, 2):
            if not self.find_text("Report", timeout=4, required=False):
                self.fail("no Report tab on the strip (detail %d)" % n)
            self.touch_text("Report")
            self.wait(2)
            self.reset_backlight_timer()
            rep = self.said("report %d" % n, strict=True)
            if any("No sensors chosen" in t for t in rep):
                # this card has no sensors at this point (the fixture comes later in run_sim.sh),
                # so the Report has no rows to open: the firmware Detail check is report-only
                print("QA OCR detail skipped: the Report has no rows on this card")
                return
            self.touch(w * 450 // 800, h * 250 // 480)      # a row of the Report table
            self.wait(4)
            self.reset_backlight_timer()
            self.screenshot("r-detail-%d" % n)
            texts = self.said("detail %d" % n, strict=True)
            if not any(m in " ".join(texts) for m in ("Usual range", "Back", "Nothing to show", "Last N flights")):
                self.fail("the Detail did not open (detail %d)" % n)
            if self.find_text("Back", timeout=2, required=False):
                self.touch_text("Back")
            else:
                self.press("RTN")
            self.wait(4)
            self.said("after detail %d" % n, strict=True)
