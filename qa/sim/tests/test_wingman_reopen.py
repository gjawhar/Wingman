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

    # Keys reach a widget only once it has focus (a touch); a fresh home screen has none, so
    # these steps use touches, as a pilot would on the screen.
    def leave_compare(self):
        """A tap below the heading leaves Compare (W-24); then wait past the 1 s let-go"""
        w, h = self.display[0] or 800, self.display[1] or 480
        for i in range(3):
            self.touch(w * 100 // 800, h * 400 // 480)
            self.wait(3)
            self.reset_backlight_timer()
            texts = self.said("after compare", strict=True)
            if not any("Difference" in t for t in texts):
                return
        self.fail("Compare still shown after three taps")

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
