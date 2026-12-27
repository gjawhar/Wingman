"""Opens Wingman's settings through the real Ethos form, reads the rows, and closes it back
to the home screen (QA, 2026-12-23). Used by qa/sim/run_sim_upgrade.sh before and after an
install: closing the form makes the widget write its storage; after the upgrade the form must
open with no error and show the settings rows.
    python3 tests/run_tests.py --port 8767 wingman_settings_roundtrip
"""
import os

from ethos_test import EthosBaseTest
from test_wingman_settings4 import WingmanSettings4


class WingmanSettingsRoundtrip(WingmanSettings4):
    TITLE = "Wingman settings opened and closed (upgrade check)"

    def steps(self):
        return [self.home, self.open_settings, self.read_rows, self.close_settings]

    def read_rows(self):
        """Every settings row, scrolling down, with no error text"""
        w, h = self.display[0] or 800, self.display[1] or 480
        seen = []
        want = ("Ignition", "Engine", "Propeller diameter")
        extra = os.environ.get("QA_WANT_EXTRA", "")      # e.g. 4.1.1's "Low idle switch"
        if extra:
            want = want + tuple(x for x in extra.split("|") if x)
        # 4.1 adds about a dozen rows (switches, flight screen, timer, fuel, tuning modes): swipe until
        # the plane rows are seen, up to 30 pages
        for i in range(30):
            texts = self.said("settings page %d" % i, strict=True)
            seen += [t for t in texts if t not in seen]
            if all(any(l.lower() in t.lower() for t in seen) for l in want):
                break
            self.swipe(w // 2, h * 75 // 100, w // 2, h * 45 // 100)
            self.wait(1)
        print("QA OCR rows seen: %s" % " | ".join(seen)[:1500])
        # the value OCR reads right after each row label (what an upgrade must keep)
        rows = ("Trigger switch", "Trigger delay", "Flights before Flight Counter", "Plane power switch",
                "Ignition switch", "Temperature limit", "Voltage limit", "Engine", "Propeller diameter",
                "Propeller pitch", "Flight screen shows", "Flight screen layout", "Timer", "Tank size")
        vals = []
        for r in rows:
            v = ""
            for i, t in enumerate(seen):
                if t.strip().lower().startswith(r.lower()) and i + 1 < len(seen):
                    v = seen[i + 1].strip()
                    break
            vals.append("%s=%s" % (r, v))
        print("QA SETTINGS " + " ;; ".join(vals))
        for label in want:
            if not any(label.lower() in t.lower() for t in seen):
                self.fail("row missing after the upgrade: " + label)

    def close_settings(self):
        """RTN until the home screen"""
        for i in range(5):
            self.press("RTN")
            self.wait(1.5)
            low = " ".join(self.said("closing %d" % i)).lower()
            if not any(m in low for m in ("configure screens", "layout", "ignition switch", "engine")):
                break
        self.screenshot("roundtrip-home")
