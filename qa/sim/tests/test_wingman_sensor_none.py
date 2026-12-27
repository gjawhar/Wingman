"""Sets a sensor row to none through the real Ethos picker (4.6.0, qa/sim/sensor_none_check.sh).

QA_STEP=clear: the row holds a sensor; pick "---" in its picker; it shows "Not set"; leave settings.
QA_STEP=still: open settings again (after a reload): the row is still empty, the row beside it is not.
QA_STEP=again: pick the sensor again; it shows; leave settings.
"""
import os

from test_wingman_settings4 import WingmanSettings4

ROW = os.environ.get("QA_ROW", "Receiver voltage")


class WingmanSensorNone(WingmanSettings4):
    TITLE = "Wingman sensor row set to none"

    def steps(self):
        self.mode = os.environ.get("QA_STEP", "clear")
        act = {"clear": self.clear, "still": self.still, "again": self.again}[self.mode]
        return [self.home, self.open_settings, self.open_group, act, self.close_settings]

    def open_group(self):
        """The sensors are in a folded group since 4.6.0 (4.5.0, the old build here, has none)"""
        if self.find_row(ROW, tries=2):
            return
        if self.find_text("Count a flight when", timeout=1, required=False) or self.find_row("Flight history", tries=2):
            self.to_top()
            self.folded("Sensors", "Cylinder 1 temp")

    def row_texts(self, label):
        lab = self.find_row(label, tries=30)
        if not lab:
            self.fail("row not found: " + label)
        y = lab.center[1]
        els = [t for t in self.read_screen() if abs(t.center[1] - y) < 18 and t.center[0] > lab.center[0] + 40]
        els.sort(key=lambda t: t.center[0])
        print("QA ROW %s [%s]: %s" % (label, self.mode, " | ".join(t.text for t in els)))
        return lab, [t.text for t in els]

    def no_switches(self):
        texts = " ".join(self.said("sensor rows", strict=True)).lower()
        if ROW != "Voltage sag" and "find sensors" in texts:      # 4.5.0 is run up to its refilled row
            self.fail("Find sensors is still on the page")

    def pick(self, lab, wanted):
        w = self.display[0] or 800
        self.touch(w * 560 // 800, lab.center[1])
        self.wait(1.5)
        self.screenshot("sn-picker-" + self.mode)
        # Ethos's list: "Sensor" on top, "---" right under it (the OCR doesn't read dashes), then
        # the sensors; the page behind it is still read, so only what stands under its title counts
        title = [t for t in self.read_screen() if t.text.strip() == "Sensor"]
        if not title:
            self.fail("the picker did not open: %s" % " | ".join(self.said("picker"))[:300])
        x, y = title[0].center
        if self.mode == "clear":
            self.touch(x, y + 50 * (self.display[1] or 480) // 480)
        else:
            hit = [t for t in self.read_screen() if t.text.strip() in wanted and t.center[1] > y and abs(t.center[0] - x) < 170]
            if not hit:
                self.fail("%s not offered by the picker" % (wanted,))
            self.touch(*hit[0].center)
        self.wait(1.5)
        return self.said("after the pick")

    def is_empty(self, texts):
        if ROW == "Voltage sag":          # 4.5.0 showed "0" for a "---" sensor
            return not any("rxbatt" in t.lower() for t in texts)
        return any("not set" in t.lower() for t in texts)

    def clear(self):
        lab, before = self.row_texts(ROW)
        self.no_switches()
        self.screenshot("sn-rows-before")
        if not before or any("not set" in t.lower() for t in before):
            self.fail("the row holds no sensor to begin with: %s" % before)
        self.pick(lab, None)
        self.wait(2)
        _, after = self.row_texts(ROW)
        self.screenshot("sn-rows-cleared")
        if not self.is_empty(after):
            self.fail("the emptied row does not say Not set: %s" % after)

    def still(self):
        self.wait(5)                      # the search that opening settings starts
        _, now = self.row_texts(ROW)
        self.screenshot("sn-rows-still")
        if not self.is_empty(now):
            self.fail("the emptied row was filled again: %s" % now)

    def again(self):
        lab, _ = self.row_texts(ROW)
        self.pick(lab, tuple(os.environ.get("QA_SENSOR", "RxBatt").split("|")))
        self.wait(2)
        _, now = self.row_texts(ROW)
        self.screenshot("sn-rows-again")
        if any("not set" in t.lower() for t in now):
            self.fail("the picked sensor does not show: %s" % now)

    def close_settings(self):
        for i in range(5):
            self.press("RTN")
            self.wait(1.5)
            low = " ".join(self.said("closing %d" % i)).lower()
            if not any(m in low for m in ("configure screens", "layout", "ignition switch", "voltage limit", "voltage alarm", "cylinder 1", "rssi")):
                break
