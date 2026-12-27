"""Is this 800x480 shot the split Flight screen (4.4.0), or the big timer? Exit 0 when it is
the one asked for. A run that never opened the page must go red.
    python3 qa/sim/split_check.py <shot.png> split|big

Split: page background shows between the timer's block and the readings (y 257) and between the
two columns of readings (x 400). Big timer: the timer's block is still there at y 257.
"""
import sys

from PIL import Image

im = Image.open(sys.argv[1]).convert("RGB")
if im.size != (800, 480):
    sys.exit("shot is %dx%d, not 800x480" % im.size)
bg = im.getpixel((5, 257))
near = lambda a, b: all(abs(x - y) <= 6 for x, y in zip(a, b))
row = sum(near(im.getpixel((x, 257)), bg) for x in range(20, 780, 4)) / 190
col = sum(near(im.getpixel((400, y)), bg) for y in range(270, 465, 4)) / 49
block = not near(im.getpixel((770, 200)), bg)
kind = "split" if row > 0.97 and col > 0.97 and block else "big" if row < 0.2 and block else "neither"
print("%s: %s (gap row %.2f, gap column %.2f, timer block %s)" % (sys.argv[1], kind, row, col, block))
sys.exit(0 if kind == sys.argv[2] else 1)
