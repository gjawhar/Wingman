"""Opens Wingman's settings through the real Ethos form, reads every row and its value, and
closes it back to the home screen (QA, 2026-12-23). Used by qa/sim/run_sim_upgrade.sh before
and after an install: closing the form makes the widget write its storage; after the upgrade
the form must open with no error and show the same values, under the names of either version.
    python3 tests/run_tests.py --port 8767 wingman_settings_roundtrip
"""
from test_wingman_settings4 import FRONT, WingmanSettings4

# what a row is called today, and before 4.6.0
ROWS = {"count switch": ("count a flight when", "trigger switch"),
        "count delay": ("after it stays on for", "trigger delay"),
        "ignition switch": ("ignition switch", "ignition switch (ends the flight)"),
        "timer": ("flight screen timer", "timer"),
        "temperature alarm": ("temperature alarm", "temperature limit"),
        "voltage alarm": ("voltage alarm", "voltage limit"),
        "earlier flights": ("flights before wingman", "flights before flight counter"),
        "tank": ("tank size",)}


class WingmanSettingsRoundtrip(WingmanSettings4):
    TITLE = "Wingman settings opened and closed (upgrade check)"

    def steps(self):
        return [self.home, self.open_settings, self.read_rows, self.leave]

    def scan(self, vals, seen, where, pages=30):
        """Pages down to the end of the page; the value is what stands right of its label"""
        w, h = self.display[0] or 800, self.display[1] or 480
        last = None
        for i in range(pages):
            els = list(self.read_screen())
            texts = [t.text for t in els]
            print("QA OCR %s %d: %s" % (where, i, " | ".join(texts)[:500]))
            if any("error" in t.lower() for t in texts):
                self.fail("an error on the settings page: " + " | ".join(texts)[:300])
            seen += [t for t in texts if t not in seen]
            for key, names in ROWS.items():
                for lab in els:
                    if lab.text.strip().lower() in names:
                        right = [t for t in els if abs(t.center[1] - lab.center[1]) < 18 and t.center[0] > lab.center[0] + 40]
                        right.sort(key=lambda t: t.center[0])
                        if right:
                            vals[key] = " ".join(t.text.strip() for t in right)
            if texts == last:
                return
            last = texts
            self.swipe(w // 2, h * 75 // 100, w // 2, h * 45 // 100)
            self.wait(1)

    def read_rows(self):
        """Every settings row, scrolling down, with no error text"""
        vals, seen = {}, []
        self.scan(vals, seen, "page")
        if any(FRONT[0].lower() in t.lower() for t in seen):       # 4.6.0 and later: open both groups too
            for group in ("Flight history", "Sensors"):
                self.to_top()
                if not self.find_row(group):
                    self.fail("group not found: " + group)
                self.touch_text(group)
                self.wait(1.5)
                self.scan(vals, seen, group)
        print("QA OCR rows seen: %s" % " | ".join(seen)[:1500])
        print("QA SETTINGS " + " ;; ".join("%s=%s" % (k, vals.get(k, "")) for k in ROWS))
        missing = [k for k in ("count switch", "count delay", "ignition switch", "timer", "temperature alarm", "voltage alarm")
                   if not any(t.strip().lower() in ROWS[k] for t in seen)]
        if missing:
            self.fail("rows missing: " + ", ".join(missing))
