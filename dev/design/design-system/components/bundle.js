/* @ds-bundle: {"format":4,"namespace":"EthosDS","components":[]} */
/* Ethos family design system v1: the mockup renderer.
   Draws Ethos widget screens on a canvas at their real pixel size, from the
   design system's tokens (palette, Ethos font scale, spacing, radii) and its
   components (tile, chart, status line, report table, buttons...). The
   layouts are copied from Wingman 3.1.0's paint code (draw.lua, screen.lua,
   wm_screens.lua) so a redraw can be checked against the real code's render.
   This is a design tool, not app code: nothing here runs on a radio. */
(function () {
  "use strict";
  var TOKENS = {"name": "Ethos family design system", "version": 1, "meta": {"source": "Wingman 3.1.0 paint code (draw.lua, screen.lua, wm_screens.lua), FlightCount main at 76893ab"}, "color": {"themes": [{"id": "dark", "name": "Dark (radio dark theme)"}, {"id": "light", "name": "Light (radio light theme)"}], "tokens": [{"name": "bg", "value": {"dark": "#1b1f26", "light": "#ffffff"}, "usage": "Widget background. Paint fills the whole slot with it first."}, {"name": "text", "value": {"dark": "#f2f4f8", "light": "#141820"}, "usage": "Main text and numbers on bg or tile (15:1 dark, 17.8:1 light)."}, {"name": "sub", "value": {"dark": "#8f98a8", "light": "#6b7383"}, "usage": "Secondary text: tile labels (upper case XS), column heads, usual ranges, grey status words, the last-flight time (5.7:1 dark, 4.8:1 light on bg; 4.4 and 4.1 on tile, just under 4.5)."}, {"name": "dim", "value": {"dark": "#4f5868", "light": "#b9c0cc"}, "usage": "Month letters before logging began. Fails contrast on purpose (2.3:1 dark, 1.8:1 light): it marks months with no data, never carries a fact on its own."}, {"name": "tile", "value": {"dark": "#2b323e", "light": "#eceff4"}, "usage": "Tile, count tile, live tile, report button and highlighted-row fill; usual-range band in the detail timeline."}, {"name": "bar", "value": {"dark": "#404c5e", "light": "#bec6d3"}, "usage": "Chart bars for past months and trend-strip bars for past flights. Graphic only (1.9:1 dark, 1.7:1 light), always with a number or label beside it."}, {"name": "acc", "value": {"dark": "#3ccf6e", "light": "#1f9d4f"}, "usage": "Accent and green status: Today when above 0, this month's bar, Normal and All clear squares, the focus frame, the selected button, the Flight N logged pill. Light value is 3.5:1 on white: fine for the big Today number, weak for small text (flagged)."}, {"name": "acc-ink", "value": {"dark": "#0d1a12", "light": "#ffffff"}, "usage": "Text on acc (selected button, logged pill): 8.8:1 dark, 3.5:1 light (flagged)."}, {"name": "warn", "value": {"dark": "#f0a02c", "light": "#d9820b"}, "usage": "Yellow status: Up/Down squares at the yellow step, No data, the countdown text and bar, warning status lines, voltage 7.4-7.5 V. Light value is 2.9:1 on white as text (flagged); squares and bars are fine."}, {"name": "bad", "value": {"dark": "#ff5d5d", "light": "#d63a3a"}, "usage": "Red status: red-step squares, Limit reached, a limit shown as reached, read errors, voltage under 7.4 V. 5.5:1 dark, 4.6:1 light."}, {"name": "grid", "value": {"dark": "#3a4250", "light": "#d2d8e1"}, "usage": "Hairlines: chart baseline, panel and band rules, dotted avg/takeoff/limit lines, unselected button outline, optional widget border."}, {"name": "info", "value": {"dark": "#34506b", "light": "#34506b"}, "usage": "Note pill background (for example Pre-filled 250 from v1). Same in both themes."}, {"name": "info-ink", "value": {"dark": "#e8f1ff", "light": "#ffffff"}, "usage": "Text on info: 7.4:1 dark, 8.4:1 light."}, {"name": "screen", "value": {"dark": "#2c2c2c", "light": "#dcdcdc"}, "usage": "Ethos's own screen colour around a widget slot, used only to frame mockups (render-harness value, not measured on a radio)."}]}, "type": {"fonts": [], "families": {"ethos": "Roboto, Helvetica, Arial, sans-serif"}, "groups": [{"name": "Ethos built-in fonts (X20RS, Ethos 1.6.7)", "family": "ethos", "styles": [{"name": "xxl", "fontSize": "40px", "lineHeight": "49px", "fontWeight": 400, "sample": "143", "usage": "FONT_XXL, 49 px tall, digit 24 px wide. Hero numbers: Today on the counter page, the flight number in the full-screen band, live values. Drawn twice 1 px apart for bold (Ethos has no bold XXL). Falls back to XL."}, {"name": "xl", "fontSize": "30px", "lineHeight": "37px", "fontWeight": 400, "sample": "143", "usage": "FONT_XL, 37 px, digit 19 px. Today in smaller tiles, the flight number in the standard panel. Falls back to L bold."}, {"name": "lb", "fontSize": "22px", "lineHeight": "27px", "fontWeight": 700, "sample": "Extra 330SC", "usage": "FONT_L_BOLD, 27 px, digit 14 px. Model name, Lifetime/Month/Year tile numbers, count tile numbers."}, {"name": "l", "fontSize": "22px", "lineHeight": "27px", "fontWeight": 400, "sample": "Cylinder 1 max temp", "usage": "FONT_L, 27 px. Report table rows at full screen (800x480)."}, {"name": "b", "fontSize": "20px", "lineHeight": "25px", "fontWeight": 700, "sample": "3 changes", "usage": "FONT_BOLD, 25 px, digit 12 px. Result words in the full-screen band, flagged rows at standard size, the chart's 250 earlier."}, {"name": "std", "fontSize": "20px", "lineHeight": "25px", "fontWeight": 400, "sample": "Cyl 1 max temp", "usage": "FONT_STD, 25 px. Report rows at standard size, band facts at full screen, the live tile's usual run-up."}, {"name": "sb", "fontSize": "15px", "lineHeight": "18px", "fontWeight": 700, "sample": "Flight 254 logged", "usage": "FONT_S_BOLD, 18 px, digit 9 px. Pills, selected buttons, the result mark, detail headline."}, {"name": "s", "fontSize": "15px", "lineHeight": "18px", "fontWeight": 400, "sample": "Trigger SF\u2193 - 5 s delay", "usage": "FONT_S, 18 px. Status line, last-flight time, panel facts, button labels, detail hint."}, {"name": "xsb", "fontSize": "13px", "lineHeight": "16px", "fontWeight": 700, "sample": "12", "usage": "FONT_XS_BOLD, 16 px. Chart bar values, NO TRIGGER and READ ERROR in small slots."}, {"name": "xs", "fontSize": "12px", "lineHeight": "15px", "fontWeight": 400, "sample": "FLIGHTS PER MONTH", "usage": "FONT_XS, 15 px, digit 8 px. Tile labels (upper case, sub), column heads at standard size, axis labels, notes, Change 1 of 3."}]}]}, "spacing": {"tokens": [{"name": "edge-l", "value": "18px", "usage": "Left margin of the counter page, detail and live screens."}, {"name": "edge-m", "value": "14px", "usage": "Left margin of the report panel and band; right margin of the header."}, {"name": "edge-s", "value": "8px", "usage": "Margin in the wide, half and small slots."}, {"name": "gap", "value": "10px", "usage": "Between tiles, and tile inner padding."}, {"name": "gap-l", "value": "12px", "usage": "Count tile inner padding; gap before a following label."}, {"name": "tile-pad-live", "value": "16px", "usage": "Live tile inner padding."}, {"name": "badge-gap", "value": "17px", "usage": "Status square (11 px) plus 6 px before its word."}]}, "radius": {"tokens": [{"name": "radius-tile", "value": "8px", "usage": "Tiles, count tile, live tiles, focus frame."}, {"name": "radius-button", "value": "6px", "usage": "Buttons, Flight report button, dialog box."}, {"name": "radius-row", "value": "4px", "usage": "Highlighted table row; inner edge of a 2 px focus frame."}, {"name": "radius-pill", "value": "50%", "usage": "Pills and bars: half their height."}]}, "size": {"note": "Fixed sizes from the 3.1.0 code.", "tokens": [{"name": "status-square", "value": "11px", "usage": "The square beside every status word."}, {"name": "focus-ring", "value": "2px", "usage": "Accent frame while a tile or button has the wheel's focus."}, {"name": "button-h", "value": "28px", "usage": "Detail page buttons (Next change 120 px, Back 104 px wide)."}, {"name": "report-button-h", "value": "30px", "usage": "Flight report button on the counter page header."}, {"name": "panel-w", "value": "136px", "usage": "Report left panel at standard size; table starts at x 166."}, {"name": "count-tile", "value": "164px", "usage": "Count tile width in the full-screen band (74 px tall); 140 x 96 in the standard panel."}, {"name": "band-min-h", "value": "400px", "usage": "A slot this tall or taller uses the full-screen band arrangement."}, {"name": "plot-segments", "value": "150", "usage": "Most line segments a timeline draws (instruction budget)."}]}};
  var FAMILY = "Roboto, Helvetica, Arial, sans-serif";

  // Ethos built-in fonts, X20RS 1.6.7: height in px (measured), bold or not.
  // Canvas draws them at 0.82 x height with the baseline at 0.78 x height,
  // the same mapping as the repo's render harness.
  var FONTS = {
    xs: { h: 15, bold: false, ethos: "FONT_XS" }, xsb: { h: 16, bold: true, ethos: "FONT_XS_BOLD" },
    s: { h: 18, bold: false, ethos: "FONT_S" }, sb: { h: 18, bold: true, ethos: "FONT_S_BOLD" },
    std: { h: 25, bold: false, ethos: "FONT_STD" }, b: { h: 25, bold: true, ethos: "FONT_BOLD" },
    l: { h: 27, bold: false, ethos: "FONT_L" }, lb: { h: 27, bold: true, ethos: "FONT_L_BOLD" },
    xl: { h: 37, bold: false, ethos: "FONT_XL" }, xxl: { h: 49, bold: false, ethos: "FONT_XXL" }
  };

  function themeNow() {
    var t = document.documentElement.getAttribute("data-theme");
    return t === "light" ? "light" : "dark";
  }
  function palette(theme) {
    theme = theme || themeNow();
    var p = {};
    TOKENS.color.tokens.forEach(function (t) {
      var v = typeof t.value === "string" ? t.value : (t.value[theme] || t.value.dark);
      p[t.name.replace(/-(\w)/g, function (_, c) { return c.toUpperCase(); })] = v;
    });
    return p;
  }

  // ------------------------------------------------------------ draw context
  function D(ctx, p) { this.c = ctx; this.p = p; this.cur = null; }
  D.prototype.font = function (size) {
    var f = FONTS[size] || FONTS.s;
    if (this.cur !== size) {
      this.c.font = (f.bold ? "700 " : "400 ") + Math.floor(f.h * 0.82) + "px " + FAMILY;
      this.cur = size;
    }
    return f;
  };
  // Widths use the render harness's per-font estimate (characters x height x ratio, from the
  // X20RS "8" measurements) so layout choices match the 3.1.0 renders. Real radio widths come
  // from the Ethos simulator (QA); set EthosDS.metrics = "canvas" to measure the browser font.
  var WIDTH = { xs: 0.53, xsb: 0.50, s: 0.50, sb: 0.50, std: 0.48, b: 0.52, l: 0.52, lb: 0.56, xl: 0.51, xxl: 0.49 };
  D.prototype.measure = function (size, text) {
    var f = this.font(size);
    text = String(text);
    if (window.EthosDS && window.EthosDS.metrics === "canvas") return [this.c.measureText(text).width, f.h];
    return [Array.from(text).length * f.h * (WIDTH[size] || 0.5), f.h];
  };
  D.prototype.fit = function (text, maxW, size) {
    text = String(text);
    if (this.measure(size, text)[0] <= maxW) return text;
    for (var i = text.length - 1; i >= 1; i--) {
      var cut = text.slice(0, i) + "..";
      if (this.measure(size, cut)[0] <= maxW) return cut;
    }
    return "";
  };
  D.prototype.text = function (x, y, text, col, size, maxW) {
    size = size || "s";
    text = text == null ? "" : String(text);
    if (maxW) text = this.fit(text, maxW, size);
    var f = this.font(size);
    this.c.fillStyle = col;
    this.c.fillText(text, Math.floor(x), Math.floor(y) + Math.floor(f.h * 0.78));
  };
  D.prototype.textRight = function (xr, y, text, col, size) {
    var w = this.measure(size, text)[0];
    this.text(xr - w, y, text, col, size);
  };
  D.prototype.textCenter = function (xc, y, text, col, size) {
    var w = this.measure(size, text)[0];
    this.text(xc - w / 2, y, text, col, size);
  };
  D.prototype.label = function (x, y, text) { this.text(x, y, String(text).toUpperCase(), this.p.sub, "xs"); };
  // first size whose width fits; bold = drawn twice 1 px apart (Ethos has no bold XL/XXL)
  D.prototype.number = function (x, y, value, sizes, maxW, col, bold) {
    var text = value == null ? "--" : String(value);
    for (var i = 0; i < sizes.length; i++) {
      var m = this.measure(sizes[i], text);
      if (m[0] + (bold ? 1 : 0) <= maxW || i === sizes.length - 1) {
        if (bold) this.text(x + 1, y, text, col, sizes[i]);
        this.text(x, y, text, col, sizes[i]);
        return [m[0] + (bold ? 1 : 0), m[1]];
      }
    }
  };
  D.prototype.rect = function (x, y, w, h, col) {
    this.c.fillStyle = col;
    this.c.fillRect(Math.floor(x), Math.floor(y), Math.max(0, Math.floor(w)), Math.max(0, Math.floor(h)));
  };
  D.prototype.frame = function (x, y, w, h, col) {
    this.c.strokeStyle = col; this.c.lineWidth = 1; this.c.setLineDash([]);
    this.c.strokeRect(Math.floor(x) + 0.5, Math.floor(y) + 0.5, Math.floor(w) - 1, Math.floor(h) - 1);
  };
  D.prototype.round = function (x, y, w, h, r, col, topOnly) {
    x = Math.floor(x); y = Math.floor(y); w = Math.floor(w); h = Math.floor(h);
    if (w <= 0 || h <= 0) return;
    r = Math.floor(Math.min(r, w / 2, h / 2));
    var c = this.c; c.fillStyle = col;
    if (r < 2) { c.fillRect(x, y, w, h); return; }
    var rb = topOnly ? 0 : r;
    c.beginPath();
    c.moveTo(x + r, y); c.lineTo(x + w - r, y); c.arcTo(x + w, y, x + w, y + r, r);
    c.lineTo(x + w, y + h - rb); if (rb) c.arcTo(x + w, y + h, x + w - rb, y + h, rb);
    c.lineTo(x + rb, y + h); if (rb) c.arcTo(x, y + h, x, y + h - rb, rb);
    c.lineTo(x, y + r); c.arcTo(x, y, x + r, y, r); c.closePath(); c.fill();
  };
  D.prototype.line = function (x0, y0, x1, y1, col, dotted, width) {
    var c = this.c; c.strokeStyle = col; c.lineWidth = width || 1;
    c.setLineDash(dotted ? [2, 3] : []);
    c.beginPath(); c.moveTo(Math.floor(x0) + 0.5, Math.floor(y0) + 0.5); c.lineTo(Math.floor(x1) + 0.5, Math.floor(y1) + 0.5); c.stroke();
    c.setLineDash([]);
  };
  D.prototype.square = function (x, y, col) { this.rect(x, y, 11, 11, col); };

  // ------------------------------------------------------------ components
  var C = {};

  // Pill: rounded label (status "Flight 254 logged", notes)
  C.pill = function (d, x, y, text, bg, ink, size) {
    size = size || "sb";
    var m = d.measure(size, text), ph = m[1] + 6, pw = m[0] + ph;
    d.round(x, y, pw, ph, ph / 2, bg);
    d.text(x + ph / 2, y + 3, text, ink, size);
    return [pw, ph];
  };
  // Progress bar (trigger delay countdown)
  C.bar = function (d, x, y, w, h, frac, fg, bg) {
    d.round(x, y, w, h, h / 2, bg);
    var fw = Math.floor(w * Math.max(0, Math.min(1, frac || 0)));
    if (fw > 0) d.round(x, y, Math.max(fw, h), h, h / 2, fg);
  };
  // Tile: label on top, number centred below, optional note line
  C.tile = function (d, x, y, w, h, label, value, o) {
    o = o || {};
    var p = d.p;
    d.round(x, y, w, h, 8, p.tile);
    var pad = 10;
    d.label(x + pad, y + 6, label);
    var lh = d.measure("xs", "8")[1];
    var sizes = o.sizes || ["xl", "lb", "std"];
    var text = value == null ? "--" : String(value);
    var nh = 0;
    for (var i = 0; i < sizes.length; i++) {
      var m = d.measure(sizes[i], text);
      if (m[0] + 1 <= w - 2 * pad || i === sizes.length - 1) { nh = m[1]; break; }
    }
    var top = y + 6 + lh, bottom = y + h - (o.note ? 22 : 6);
    var ny = top + Math.max(0, Math.floor((bottom - top - nh) / 2));
    d.number(x + pad, ny, value, sizes, w - 2 * pad, o.color || p.text, o.bold);
    if (o.note) d.text(x + pad, y + h - 20, o.note, p.sub, "xs", w - 2 * pad);
  };
  // Status line: one message, most important first (kinds: idle sub warn bad counting just note)
  C.statusLine = function (d, x, y, w, size, st) {
    var p = d.p, text = st.text;
    if (st.short && d.measure(size, text)[0] > w) text = st.short;
    if (st.kind === "counting") {
      var m = d.measure(size, text);
      d.text(x, y, text, p.warn, size);
      var bx = x + m[0] + 12;
      C.bar(d, bx, y + Math.floor(m[1] / 2) - 4, Math.max(20, x + w - bx), 8, st.progress, p.warn, p.tile);
    } else if (st.kind === "just") {
      C.pill(d, x, y - 3, text, p.acc, p.accInk, "sb");
    } else if (st.kind === "note") {
      C.pill(d, x, y - 3, d.fit(text, w - 24, "xsb"), p.info, p.infoInk, "xsb");
    } else {
      var col = st.kind === "bad" ? p.bad : st.kind === "warn" ? p.warn : p.sub;
      d.text(x, y, text, col, size, w);
    }
  };
  var LETTERS = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"];
  var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  // 12-month bar chart
  C.chart = function (d, x, y, w, h, v, o) {
    o = o || {};
    var p = d.p, months = v.months, n = months.length, top = y;
    if (o.title) { d.label(x, y, "Flights per month"); top = y + 20; }
    var bottomPad = (o.letters ? 18 : 0) + (o.range ? 16 : 0);
    var base = y + h - bottomPad - 1;
    var maxBar = base - top - (o.values ? 18 : 0);
    var slot = w / n, bw = Math.max(4, Math.floor(slot * 0.66));
    var peak = 1, first = null, i, mo, bx, bh;
    months.forEach(function (m, k) { if (m.n != null && m.n > peak) peak = m.n; if (m.n != null && first == null) first = k + 1; });
    function bh_(nn) { return Math.max(3, Math.floor(nn / peak * maxBar + 0.5)); }
    if (o.avg && first === 1 && v.avg > 0 && maxBar > 40) {
      var ay = Math.floor(base - v.avg / peak * maxBar);
      d.line(x, ay, x + w, ay, p.grid, true);
      d.text(x + 2, ay - 16, "avg " + Math.floor(v.avg + 0.5), p.sub, "xs");
    }
    var radius = Math.max(2, Math.floor(bw / 5));
    for (i = 0; i < n; i++) {
      mo = months[i]; if (mo.n == null) continue;
      bx = Math.floor(x + i * slot + (slot - bw) / 2);
      var col = i === n - 1 ? p.acc : p.bar;
      if (mo.n === 0) d.rect(bx, base - 2, bw, 2, col);
      else { bh = bh_(mo.n); if (bh < radius * 3) d.rect(bx, base - bh, bw, bh, col); else d.round(bx, base - bh, bw, bh, radius, col, true); }
    }
    d.rect(x, base, w, 2, p.grid);
    if (o.values) for (i = 0; i < n; i++) {
      mo = months[i]; if (!(mo.n > 0)) continue;
      bx = Math.floor(x + i * slot + (slot - bw) / 2);
      d.textCenter(bx + bw / 2, base - bh_(mo.n) - 17, mo.n, i === n - 1 ? p.acc : p.text, "xsb");
    }
    if (o.letters) for (i = 0; i < n; i++) {
      mo = months[i];
      bx = Math.floor(x + i * slot + (slot - bw) / 2);
      d.textCenter(bx + bw / 2, base + 3, LETTERS[mo.month - 1], i === n - 1 ? p.acc : (mo.n == null ? p.dim : p.sub), "xs");
    }
    if (first && first > 1) {
      var lx = Math.floor(x + (first - 1) * slot);
      d.line(lx, top, lx, base, p.sub, true);
      var blankW = lx - x - 8;
      if (o.earlier && v.before > 0) {
        if (maxBar >= 60) {
          if (d.measure("b", o.earlier)[0] <= blankW) {
            var cx = x + (lx - x) / 2, cy = top + maxBar / 2;
            d.textCenter(cx, cy - 14, o.earlier, p.sub, "b");
            if (o.started && d.measure("xs", o.started)[0] <= blankW) d.textCenter(cx, cy + 12, o.started, p.sub, "xs");
          }
        } else {
          var tw = d.measure("xs", o.earlier)[0];
          if (tw <= blankW) d.text(lx - 6 - tw, base - 17, o.earlier, p.sub, "xs");
        }
      }
    }
    if (o.range) {
      var f0 = months[0], fl = months[n - 1];
      d.text(x, y + h - 15, MONTHS[f0.month - 1] + " " + f0.year, p.sub, "xs");
      d.textRight(x + w, y + h - 15, MONTHS[fl.month - 1] + " " + fl.year, p.sub, "xs");
    }
  };
  function colourOf(p, name) { return name === "green" ? p.acc : name === "yellow" ? p.warn : name === "red" ? p.bad : p.sub; }
  // Status badge: an 11 px square in the status colour, then the word. A colour never stands alone.
  C.badge = function (d, x, y, word, colour, size, bold) {
    var p = d.p, fh = FONTS[size || "s"].h;
    d.square(x, y + Math.floor((fh - 11) / 2), colourOf(p, colour));
    d.text(x + 17, y, word, colour === "grey" ? p.sub : p.text, bold ? ({ l: "lb", std: "b", s: "sb", xs: "xsb" })[size] || size : size);
  };
  // Button: selected = accent fill, ink text; unselected = grid outline
  C.button = function (d, b, text, selected) {
    var p = d.p;
    if (selected) { d.round(b.x, b.y, b.w, b.h, 6, p.acc); d.textCenter(b.x + b.w / 2, b.y + 5, text, p.accInk, "sb"); }
    else { d.frame(b.x, b.y, b.w, b.h, p.grid); d.textCenter(b.x + b.w / 2, b.y + 5, text, p.text, "s"); }
  };
  // Focus frame: 2 px accent ring around a tile while it has the wheel's focus
  C.focusFrame = function (d, b, on, r) {
    var p = d.p; r = r || 8;
    if (on) { d.round(b.x, b.y, b.w, b.h, r, p.acc); d.round(b.x + 2, b.y + 2, b.w - 4, b.h - 4, r - 2, p.tile); }
    else d.round(b.x, b.y, b.w, b.h, r, p.tile);
  };
  // Flight report button (counter page header): result mark + "Flight report"
  C.reportButton = function (d, xr, y, mark, focused) {
    var p = d.p, label = "Flight report";
    var mm = d.measure("sb", mark.text), lw = d.measure("s", label)[0];
    var w = Math.floor(12 + 11 + 6 + mm[0] + 14 + lw + 12), b = { x: Math.floor(xr - w), y: y, w: w, h: 30 };
    if (focused) { d.round(b.x, b.y, b.w, b.h, 6, p.acc); d.round(b.x + 2, b.y + 2, b.w - 4, b.h - 4, 4, p.tile); }
    else d.round(b.x, b.y, b.w, b.h, 6, p.tile);
    var ty = b.y + Math.floor((30 - mm[1]) / 2), x = b.x + 12;
    d.square(x, ty + 4, colourOf(p, mark.colour));
    d.text(x + 17, ty, mark.text, p.text, "sb");
    d.text(x + 17 + mm[0] + 14, ty, label, focused ? p.acc : p.sub, "s");
    return b;
  };
  // Count tile (report home): Today and Lifetime, the counter's status or "Flight count >"
  C.countTile = function (d, b, v, selected, wide) {
    var p = d.p;
    C.focusFrame(d, b, selected);
    var x = b.x + 12, xr = b.x + b.w - 12;
    var todayCol = v.today > 0 ? p.acc : p.text;
    if (wide) {
      var x2 = b.x + Math.floor(b.w * 0.4);
      d.label(x, b.y + 8, "Today"); d.text(x, b.y + 24, v.today, todayCol, "lb");
      d.label(x2, b.y + 8, "Lifetime"); d.text(x2, b.y + 24, v.lifetime, p.text, "lb");
    } else {
      d.label(x, b.y + 12, "Today"); d.textRight(xr, b.y + 4, v.today, todayCol, "lb");
      d.label(x, b.y + 44, "Lifetime"); d.textRight(xr, b.y + 36, v.lifetime, p.text, "lb");
    }
    var st = v.tileStatus || { text: "Flight count >", kind: "sub" };
    var col = st.kind === "counting" || st.kind === "warn" ? p.warn : st.kind === "just" ? p.acc : st.kind === "bad" ? p.bad : p.sub;
    d.text(x, b.y + b.h - 22, st.text, col, "xs", b.w - 24);
  };
  // Live tile: label, value in the largest font, one line under it
  C.liveTile = function (d, x, y, w, h, label, value, sub, col) {
    var p = d.p;
    d.round(x, y, w, h, 8, p.tile);
    d.label(x + 16, y + 12, label);
    if (value == null) d.text(x + 16, y + 38, "--", p.sub, "xxl");
    else d.number(x + 16, y + 38, value, ["xxl", "xl"], w - 32, col || p.text, true);
    if (sub) d.text(x + 16, y + 100, sub, p.sub, "s", w - 32);
  };
  // Timeline plot: usual band, limit line, takeoff line, trace (thicker + status colour outside the band)
  C.timeline = function (d, px, py, pw, ph, plot, colour, usual) {
    var p = d.p;
    if (!plot) { d.rect(px, py + ph, pw, 1, p.grid); d.text(px, py + 40, "No timeline kept for this flight", p.sub, "s"); return; }
    if (plot.band) {
      var yT = py + ph - plot.band[1] * ph, yB = py + ph - plot.band[0] * ph;
      d.rect(px, yT, pw, Math.max(2, yB - yT), p.tile);
      d.text(px + pw + 12, yT - 2, usual, p.sub, "xs");
      d.text(px + pw + 12, yT + 14, "Usual range", p.sub, "xs");
    }
    if (plot.limitF) { var ly0 = py + ph - plot.limitF * ph; d.line(px, ly0, px + pw, ly0, p.grid, true); d.text(px + pw + 12, ly0 - 7, "Limit", p.sub, "xs"); }
    if (plot.takeoffF) { var cx = px + plot.takeoffF * pw; d.line(cx, py, cx, py + ph, p.grid, true); d.textCenter(cx, py + ph + 6, "Takeoff", p.sub, "xs"); }
    d.rect(px, py + ph, pw, 1, p.grid);
    var warn = colourOf(p, colour), flagged = colour === "yellow" || colour === "red";
    var lx = px + plot.fx[0] * pw, ly = py + ph - plot.fy[0] * ph;
    for (var i = 1; i < plot.n; i++) {
      var x = px + plot.fx[i] * pw, y = py + ph - plot.fy[i] * ph, hot = flagged && plot.out[i];
      d.line(lx, ly, x, y, hot ? warn : p.text, false, 1);
      if (hot) d.line(lx, ly + 1, x, y + 1, warn, false, 1);
      lx = x; ly = y;
    }
    d.text(px, py + ph + 6, "Engine start", p.sub, "xs");
    d.textRight(px + pw, py + ph + 6, "Ignition off", p.sub, "xs");
  };
  // Trend strip: last flights as bars; this flight in its status colour; flagged-not-adopted hollow
  C.trend = function (d, bx, by, bh, tr, range, colour) {
    var p = d.p, flagged = colour === "yellow" || colour === "red";
    var vals = tr.filter(function (t) { return t.value != null; }).map(function (t) { return t.value; });
    var lo = Math.min.apply(null, vals), hi = Math.max.apply(null, vals);
    if (range) { lo = Math.min(lo, range.lo); hi = Math.max(hi, range.hi); }
    if (hi - lo < 1) hi = lo + 1;
    tr.forEach(function (t, i) {
      var x = bx + i * 14, last = i === tr.length - 1;
      var hgt = t.value == null ? 3 : Math.max(3, Math.floor((t.value - lo) / (hi - lo) * (bh - 6)) + 4);
      var c = last ? (flagged ? colourOf(p, colour) : p.text) : p.bar;
      if (t.flagged && !last) d.frame(x, by + bh - hgt, 9, hgt, p.bar);
      else d.rect(x, by + bh - hgt, 9, hgt, c);
    });
  };

  // ------------------------------------------------------------ fixtures (the render harness's data)
  function months(counts) {
    var out = [];
    for (var i = 0; i < 12; i++) {
      var mm = 10 + i, yy = 2025;
      if (mm > 12) { mm -= 12; yy = 2026; }
      out.push({ month: mm, year: yy, n: counts[i] });
    }
    return out;
  }
  var FIX = {};
  FIX.idle = { name: "Extra 330SC", ready: true, today: 3, lifetime: 143, month: 12, year: 137, monthLabel: "Sep", yearLabel: "2026",
    before: 0, avg: 143 / 12, months: months([4, 2, 0, 1, 6, 11, 18, 22, 25, 19, 23, 12]), last: "Last flight today 10:12 AM",
    status: { kind: "idle", text: "Trigger SF\u2193 - 5 s delay" } };
  function variant(over) { var o = {}, k; for (k in FIX.idle) o[k] = FIX.idle[k]; for (k in over) o[k] = over[k]; return o; }
  FIX.counting = variant({ status: { kind: "counting", text: "Counting 3 s", progress: 0.4 } });
  FIX.just = variant({ today: 4, lifetime: 144, month: 13, year: 138, months: months([4, 2, 0, 1, 6, 11, 18, 22, 25, 19, 23, 13]),
    last: "Last flight today 2:20 PM", status: { kind: "just", text: "Flight 144 logged" } });
  FIX.counted = variant({ status: { kind: "sub", text: "Counted - power-cycle to count again", short: "Counted this power-up" } });
  FIX.noswitch = variant({ status: { kind: "warn", text: "No trigger switch - set one in widget settings", short: "No trigger switch" } });
  FIX.error = variant({ ready: false, error: true, monthLabel: "Month", yearLabel: "Year", last: "",
    status: { kind: "bad", text: "Can't read flight log - retrying" } });
  FIX.day1 = variant({ today: 0, lifetime: 150, month: 0, year: 0, yearLabel: "Since 9/26", before: 150, avg: 0,
    months: months([null, null, null, null, null, null, null, null, null, null, null, 0]), last: "No flights logged yet",
    status: { kind: "idle", text: "Trigger SF\u2193 - 5 s delay" } });
  FIX.note = variant({ status: { kind: "note", text: "Pre-filled 250 from v1 - check in Settings" } });

  var ROWS = [
    { key: "t1max", label: "Cylinder 1 max temp", value: "223\u00b0", usual: "218-221", word: "Normal", colour: "green" },
    { key: "t2max", label: "Cylinder 2 max temp", value: "297\u00b0", usual: "268-276", word: "Up 21", colour: "yellow" },
    { key: "spread", label: "Cylinder spread", value: "74\u00b0", usual: "49-58", word: "Up 18", colour: "yellow" },
    { key: "runup", label: "Ground run-up RPM", value: "--", usual: "6,225-6,373", word: "Short run-up", colour: "grey" },
    { key: "ftRpm", label: "Full-throttle RPM", value: "7,290", usual: "6,790-6,899", word: "Up 390", colour: "red" },
    { key: "sag", label: "Voltage sag", value: "0.24 V", usual: "0.22-0.24", word: "Normal", colour: "green" },
    { key: "vfr24", label: "VFR 2.4G low", value: "96%", usual: "94-97", word: "Normal", colour: "green" },
    { key: "vfr9", label: "VFR 900M low", value: "92%", usual: "90-94", word: "Normal", colour: "green" },
    { key: "rssi24", label: "RSSI 2.4G low", value: "62 dB", usual: "60-63", word: "Normal", colour: "green" },
    { key: "rssi9", label: "RSSI 900M low", value: "57 dB", usual: "55-58", word: "Normal", colour: "green" }
  ];
  FIX.report = { number: 143, result: "3 changes", rows: ROWS, landed: "Landed 10:12 AM", dur: "7 min 32 s",
    tempLimit: "375\u00b0F", voltLimit: "7.2 V", limitTemp: false, limitVolt: false };
  FIX.learning = { number: 143, result: "Learning 3 of 5", landed: "Landed 10:12 AM", dur: "5 min 3 s", tempLimit: "375\u00b0F", voltLimit: "7.2 V",
    rows: ROWS.map(function (r) {
      var v = { t1max: ["220\u00b0", "220-220"], t2max: ["270\u00b0", "270-270"], spread: ["50\u00b0", "50-50"], runup: ["6,300", "6,300-6,300"],
        ftRpm: ["6,800", "6,800-6,800"], sag: ["0.25 V", "0.25-0.25"], vfr24: ["96%", "96-96"], vfr9: ["92%", "92-92"], rssi24: ["62 dB", "62-62"], rssi9: ["57 dB", "57-57"] }[r.key];
      return { key: r.key, label: r.label, value: v[0], usual: v[1], word: r.key === "runup" ? "No run-up" : "Learning 3 of 5", colour: "grey" };
    }) };
  FIX.mark = { text: "3 changes", colour: "red" };

  // ------------------------------------------------------------ Flight Count screens (counter page by slot)
  function layoutOf(w, h) {
    if (w >= 600 && h >= 220) return "full";
    if (w >= 600) return "wide";
    if (w >= 300 && h >= 100) return "half";
    if (w >= 170 && h >= 70) return "small";
    return "tiny";
  }
  function todayColor(d, v) { return !v.ready ? d.p.sub : v.today > 0 ? d.p.acc : d.p.text; }
  function num(v, f) { return v.ready ? v[f] : null; }
  var S = {};
  S.countPage = function (d, w, h, v, o) {
    o = o || {};
    var p = d.p, left = 18;
    d.text(left, 6, v.name, p.text, "lb", 290);
    var xr = w - 14;
    if (o.mark) { var b = C.reportButton(d, xr, 4, o.mark, o.focusButton); xr = b.x - 12; }
    if (v.ready) d.textRight(xr, 10, v.last, p.sub, "s");
    var note = v.ready && v.before > 0 ? "incl. " + v.before + " earlier" : null;
    var top = 42, gap = 10, bottom = h - 40;
    var r1 = Math.floor((bottom - top - gap) * 0.55), r2 = bottom - top - gap - r1;
    C.tile(d, left, top, 128, r1, "Today", num(v, "today"), { sizes: ["xxl", "xl", "lb"], color: todayColor(d, v), bold: true });
    var second = ["lb", "b", "std"];
    C.tile(d, left + 138, top, 156, r1, "Lifetime", num(v, "lifetime"), { note: note, sizes: second });
    C.tile(d, left, top + r1 + gap, 128, r2, v.monthLabel, num(v, "month"), { sizes: second });
    C.tile(d, left + 138, top + r1 + gap, 156, r2, v.yearLabel, num(v, "year"), { sizes: second });
    C.statusLine(d, left, h - 30, 290, "s", v.status);
    if (v.ready) C.chart(d, 322, 42, w - 336, h - 46, v, { title: true, values: true, letters: true, range: true, avg: true,
      earlier: v.before > 0 ? v.before + " earlier" : null, started: "logging started 9/26/26" });
  };
  function markWord(d, xr, y, mark) { if (mark) d.textRight(xr, y, mark.text, colourOf(d.p, mark.colour), "sb"); }
  function monthYear(v) { return v.monthLabel + " " + v.month + "    " + v.yearLabel + " " + v.year; }
  S.wide = function (d, w, h, v, o) {
    var p = d.p;
    C.tile(d, 8, 8, 124, h - 16, "Today", num(v, "today"), { sizes: ["xxl", "xl", "lb"], color: todayColor(d, v), bold: true });
    var lx = 146;
    d.label(lx, 10, v.ready && v.before > 0 ? "Lifetime, " + v.before + " earlier" : "Lifetime");
    d.number(lx, 28, num(v, "lifetime"), ["lb", "b"], 214, p.text);
    var k = v.status.kind;
    if (k === "idle" || k === "sub") { if (v.ready) d.text(lx, h - 30, monthYear(v), p.sub, "sb", 214); }
    else C.statusLine(d, lx, h - 30, 214, "s", v.status);
    if (v.ready) C.chart(d, 372, 6, w - 384, h - 10, v, { values: true, letters: true, earlier: v.before > 0 ? v.before + " earlier" : null });
    markWord(d, w - 10, h - 30, o && o.mark);
  };
  S.half = function (d, w, h, v, o) {
    var p = d.p;
    C.tile(d, 8, 6, 132, 90, "Today", num(v, "today"), { sizes: ["xxl", "xl", "lb"], color: todayColor(d, v), bold: true });
    var rx = 152;
    d.text(rx, 4, v.name, p.sub, "sb", w - rx - 8);
    d.label(rx, 26, v.ready && v.before > 0 ? "Lifetime, " + v.before + " earlier" : "Lifetime");
    d.number(rx, 42, num(v, "lifetime"), ["lb", "b"], w - rx - 10, p.text);
    if (v.ready) d.text(rx, 78, monthYear(v), p.sub, "s", w - rx - 8);
    markWord(d, w - 8, 4, o && o.mark);
    if (v.status.kind === "idle" && v.ready) C.chart(d, 10, h - 30, w - 20, 26, v, { earlier: v.before > 0 ? v.before + " earlier" : null });
    else C.statusLine(d, 10, h - 28, w - 20, "s", v.status);
  };
  S.small = function (d, w, h, v) {
    var p = d.p, split = Math.floor(w * 0.45), k = v.status.kind;
    d.number(10, 4, num(v, "today"), ["xxl", "xl", "lb"], split - 16, todayColor(d, v), true);
    d.label(12, h - 24, "Today");
    d.rect(split, 10, 1, h - 20, p.grid);
    d.number(split + 12, 16, num(v, "lifetime"), ["lb", "b", "std"], w - split - 20, p.text);
    if (k === "warn" && /No trigger/.test(v.status.text)) d.text(split + 12, h - 24, "NO TRIGGER", p.warn, "xsb");
    else if (k === "bad") d.text(split + 12, h - 24, "READ ERROR", p.bad, "xsb");
    else d.label(split + 12, h - 24, "Lifetime");
    if (k === "counting") C.bar(d, 6, h - 7, w - 12, 5, v.status.progress, p.warn, p.tile);
    else if (k === "just") C.bar(d, 6, h - 7, w - 12, 5, 1, p.acc, p.tile);
  };
  S.tiny = function (d, w, h, v) {
    var p = d.p, split = Math.floor(w * 0.42);
    d.label(8, 2, "Today");
    d.number(8, 16, num(v, "today"), ["xl", "lb", "std"], split - 12, todayColor(d, v), true);
    d.label(split, 2, "Lifetime");
    d.number(split, 18, num(v, "lifetime"), ["lb", "std", "s"], w - split - 6, p.text);
    if (v.status.kind === "counting") C.bar(d, 4, h - 5, w - 8, 4, v.status.progress, p.warn, p.tile);
  };
  S.counter = function (d, w, h, v, o) { return S[{ full: "countPage", wide: "wide", half: "half", small: "small", tiny: "tiny" }[layoutOf(w, h)]](d, w, h, v, o); };

  // ------------------------------------------------------------ Wingman: report home
  function shortLabel(l) {
    return l.replace(/^Cylinder (\d) max temp$/, "Cyl $1 max temp").replace(/^Cylinder max temp$/, "Cyl max temp")
      .replace(/^Cylinder spread$/, "Cyl spread").replace(/^Ground run-up RPM$/, "Run-up RPM").replace(/^Full-throttle RPM$/, "Full-thr RPM");
  }
  function shortWord(w) { return w.replace(/^Learning (\d+) of (\d+)$/, "Learning $1/$2"); }
  var BOLD = { l: "lb", std: "b", s: "sb", xs: "xsb" };
  function fitTable(d, rep, L, fonts, room) {
    for (var fi = 0; fi < fonts.length; fi++) {
      var f = fonts[fi], bold = BOLD[f], fh = FONTS[f].h;
      if (!(fh <= L.pitch || fi === fonts.length - 1)) continue;
      for (var s = 0; s < 2; s++) {
        var short = s === 1, labels = rep.rows.map(function (r) { return short ? shortLabel(r.label) : r.label; });
        var lw = d.measure(L.headFont, "Metric")[0], vw = d.measure(L.headFont, "This flight")[0],
          uw = d.measure(L.headFont, "Usual")[0], sw = d.measure(L.headFont, "Status")[0];
        rep.rows.forEach(function (r, i) {
          var rf = r.colour === "yellow" || r.colour === "red" ? bold : f;
          lw = Math.max(lw, d.measure(rf, labels[i])[0]); vw = Math.max(vw, d.measure(rf, r.value)[0]);
          uw = Math.max(uw, d.measure(f, r.usual)[0]); sw = Math.max(sw, 17 + d.measure(rf, shortWord(r.word))[0]);
        });
        var spare = room - lw - vw - uw - sw;
        if (spare >= 30 || (short && fi === fonts.length - 1)) {
          L.font = f; L.bold = bold; L.fh = fh; L.labels = labels;
          L.gap = Math.max(10, Math.min(Math.floor(spare / 3), 40));
          L.colLabel = L.tableX; L.colValue = L.tableX + lw + L.gap; L.colUsual = L.colValue + vw + L.gap; L.colStatus = L.colUsual + uw + L.gap;
          L.wordW = Math.max(10, L.w - 8 - L.colStatus - 17); L.labelW = Math.max(10, Math.min(lw, L.colValue - L.gap - L.tableX));
          return true;
        }
      }
    }
    return false;
  }
  function reportLayout(d, rep, w, h) {
    var L = { w: w, h: h, rows: [] }, n = rep.rows.length;
    L.band = h >= 400 && w >= 600;
    L.headFont = L.band ? "s" : "xs";
    var headH = FONTS[L.headFont].h;
    if (L.band) {
      var xsH = FONTS.xs.h, nm = d.measure("xxl", String(rep.number)), numW = nm[0], numH = nm[1];
      L.bandH = Math.max(8 + xsH + 4 + numH + 14, 8 + 74 + 12);
      L.tableX = 14; L.numY = 8 + xsH + 4; L.resX = 14 + numW + 18;
      var bH = FONTS.b.h;
      L.resY = L.numY + Math.floor((numH - bH) / 2); L.resSq = L.resY + Math.floor((bH - 11) / 2);
      var x = L.resX + 17 + d.measure("b", rep.result)[0] + 24;
      L.tile = { x: w - 12 - 164, y: 8, w: 164, h: 74 };
      var lim = rep.tempLimit + " limit";
      ["std", "s"].some(function (f) {
        var ww = Math.max(d.measure(f, rep.landed)[0], d.measure(f, rep.dur)[0]), lw = d.measure(f, lim)[0];
        if (x + ww + 24 + lw <= L.tile.x - 10 || f === "s") { L.infoF = f; L.whenX = x; L.limX = x + ww + 24; return true; }
        return false;
      });
      var iH = FONTS[L.infoF].h;
      L.whenY1 = Math.max(8, Math.floor((L.bandH - 4 - iH - 6 - iH) / 2)); L.whenY2 = L.whenY1 + iH + 6;
      L.headY = L.bandH + 6; L.top = L.headY + headH + 10;
    } else {
      L.tableX = 166; L.headY = 4; L.top = L.headY + headH + 6;
      L.tile = { x: 10, y: h - 96 - 6, w: 140, h: 96 };
    }
    L.pitch = n > 0 ? Math.floor((h - L.top - 2) / n) : 26;
    fitTable(d, rep, L, L.band ? ["l", "std", "s"] : ["std", "s", "xs"], w - L.tableX - 8);
    L.rowH = n > 0 ? Math.min(L.pitch, L.fh + (L.band ? 14 : 10)) : L.pitch;
    L.sqOff = Math.floor((L.fh - 11) / 2);
    rep.rows.forEach(function (r, i) {
      var f = r.colour === "yellow" || r.colour === "red" ? L.bold : L.font;
      L.rows[i] = { y: L.top + i * L.rowH, f: f, label: d.fit(L.labels[i], L.labelW, f), word: d.fit(shortWord(r.word), L.wordW, f) };
    });
    return L;
  }
  function resultSquare(p, rep) {
    var sq = null;
    for (var i = 0; i < rep.rows.length; i++) { var c = rep.rows[i].colour; if (c === "red") { sq = p.bad; break; } if (c === "yellow") sq = p.warn; }
    if (rep.result === "All clear") sq = p.acc;
    return sq;
  }
  S.report = function (d, w, h, rep, v, o) {
    o = o || {};
    var p = d.p, L = reportLayout(d, rep, w, h), n = rep.rows.length, sel = o.sel;
    rep.rows.forEach(function (r, i) {
      var y = L.rows[i].y;
      if (sel === i + 1) d.round(L.tableX - 6, y - 3, w - L.tableX - 2, L.rowH - 1, 4, p.tile);
      d.square(L.colStatus, y + L.sqOff, colourOf(p, r.colour));
    });
    C.countTile(d, L.tile, v, sel === n + 1, L.band);
    if (L.band) d.rect(12, L.bandH - 4, w - 24, 1, p.grid); else d.rect(L.tableX - 12, 8, 1, h - 16, p.grid);
    var sq = resultSquare(p, rep);
    var tl = rep.tempLimit + (rep.limitTemp ? " reached" : ""), vl = rep.voltLimit + (rep.limitVolt ? " reached" : "");
    if (L.band) {
      d.text(14, 8, "Flight", p.sub, "xs");
      d.number(14, L.numY, rep.number, ["xxl", "xl"], L.resX - 30, p.text, true);
      if (sq) { d.square(L.resX, L.resSq, sq); d.text(L.resX + 17, L.resY, rep.result, p.text, "b"); }
      else d.text(L.resX, L.resY, rep.result, p.sub, "b");
      d.text(L.whenX, L.whenY1, rep.landed, p.text, L.infoF);
      d.text(L.whenX, L.whenY2, rep.dur, p.sub, L.infoF);
      d.text(L.limX, L.whenY1, tl + (rep.limitTemp ? "" : " limit"), rep.limitTemp ? p.bad : p.text, L.infoF);
      d.text(L.limX, L.whenY2, vl + (rep.limitVolt ? "" : " limit"), rep.limitVolt ? p.bad : p.text, L.infoF);
    } else {
      d.text(14, 6, "Flight", p.sub, "xs");
      d.number(14, 20, rep.number, ["xl", "lb"], 136, p.text, true);
      if (sq) { d.square(14, 66, sq); d.text(31, 62, rep.result, p.text, "sb", 119); }
      else d.text(14, 62, rep.result, p.sub, "sb", 136);
      d.text(14, 88, rep.landed, p.text, "s", 136);
      d.text(14, 107, rep.dur, p.sub, "s", 136);
      d.text(14, 134, "Limits", p.sub, "xs");
      d.text(14, 150, tl, rep.limitTemp ? p.bad : p.text, "s", 136);
      d.text(14, 170, vl, rep.limitVolt ? p.bad : p.text, "s", 136);
    }
    d.text(L.colLabel, L.headY, "Metric", p.sub, L.headFont);
    d.text(L.colValue, L.headY, "This flight", p.sub, L.headFont);
    d.text(L.colUsual, L.headY, "Usual", p.sub, L.headFont);
    d.text(L.colStatus, L.headY, "Status", p.sub, L.headFont);
    rep.rows.forEach(function (r, i) {
      var R = L.rows[i], grey = r.colour === "grey";
      d.text(L.colLabel, R.y, R.label, p.text, R.f);
      d.text(L.colValue, R.y, r.value, grey ? p.sub : p.text, R.f);
      d.text(L.colUsual, R.y, r.usual, p.sub, L.font);
      d.text(L.colStatus + 17, R.y, R.word, grey ? p.sub : p.text, R.f);
    });
    return L;
  };

  // ------------------------------------------------------------ Wingman: detail page (fixed 784x294 geometry, as 3.1.0)
  function plotFrom(pts, range, limit, counted) {
    var lo = Infinity, hi = -Infinity;
    pts.forEach(function (q) { lo = Math.min(lo, q.v); hi = Math.max(hi, q.v); });
    if (range) { lo = Math.min(lo, range.lo); hi = Math.max(hi, range.hi); }
    if (hi - lo < 1) hi = lo + 1;
    var pad = (hi - lo) * 0.1; lo -= pad; hi += pad;
    var t0 = pts[0].t, t1 = pts[pts.length - 1].t, span = t1 - t0, vs = hi - lo;
    var step = Math.max(1, Math.ceil((pts.length - 1) / 150)), plot = { n: 0, fx: [], fy: [], out: [] };
    function add(q) { plot.fx.push((q.t - t0) / span); plot.fy.push((q.v - lo) / vs); plot.out.push(range ? (q.v > range.hi || q.v < range.lo) : false); plot.n++; }
    var last = 0;
    for (var i = 0; i < pts.length; i += step) { add(pts[i]); last = i; }
    if (last !== pts.length - 1) add(pts[pts.length - 1]);
    if (range) plot.band = [(range.lo - lo) / vs, (range.hi - lo) / vs];
    if (limit > lo && limit < hi) plot.limitF = (limit - lo) / vs;
    var f = (counted - t0) / span; if (f > 0 && f < 1) plot.takeoffF = f;
    return plot;
  }
  function t2Trace() {
    var pts = [];
    for (var t = 0; t <= 452; t += 2) {
      var v;
      if (t < 80) v = 150 + (240 - 150) * (t / 80);
      else if (t < 400) v = 240 + 32 * Math.min(1, (t - 80) / 60) + 3 * Math.sin(t / 13) + (t > 230 && t < 330 ? 22 * Math.sin((t - 230) / 100 * Math.PI) : 0);
      else v = 272 - (t - 400) * 0.8;
      pts.push({ t: t, v: Math.round(v) });
    }
    return pts;
  }
  FIX.detailT2 = { label: "Cylinder 2 max temp", number: 143, value: "297\u00b0", usual: "268-276", colour: "yellow", changeIndex: 1, changeCount: 3,
    plot: plotFrom(t2Trace(), { lo: 268, hi: 276 }, 375, 90),
    trend: [269, 270, 271, 272, 273, 274, 275, 276, 268, 269, 297].map(function (x) { return { value: x }; }), range: { lo: 268, hi: 276 },
    note: "First flight outside the usual range." };
  FIX.detailRunup = { label: "Ground run-up RPM", number: 143, value: "--", usual: "6,225-6,373", colour: "grey", changeIndex: 0, changeCount: 3,
    hint: "Hold full throttle on the ground for 4 s, at least 10 s before takeoff, to compare.", plot: null,
    trend: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(function (i) { return { value: 6220 + (i * 37) % 180 }; }),
    range: { lo: 6225, hi: 6373 } };
  S.detail = function (d, w, h, det, o) {
    o = o || {};
    var p = d.p, flagged = det.colour === "yellow" || det.colour === "red";
    d.text(18, 8, det.label + ", flight " + det.number + ": " + det.value + (det.range ? ", usual " + det.usual : ""), p.text, "sb", 600);
    if (det.hint) d.text(18, 176, det.hint, p.text, "s", w - 36);
    if (det.changeIndex > 0) d.textRight(w - 14, 10, "Change " + det.changeIndex + " of " + det.changeCount, p.sub, "xs");
    C.timeline(d, 18, 40, 500, 114, det.plot, det.colour, det.usual);
    C.trend(d, 18, 200, 56, det.trend, det.range, det.colour);
    var count = det.trend.filter(function (t) { return true; }).length;
    d.text(232, 212, det.label + ", last " + count + " flights", p.sub, "xs");
    if (flagged && det.note) d.text(232, 232, det.note, p.text, "s", 280);
    var hasNext = det.changeCount > 1 && det.changeIndex > 0, sel = hasNext ? (o.sel || 1) : 2;
    if (hasNext) C.button(d, { x: 532, y: 254, w: 120, h: 28 }, "Next change", sel === 1);
    C.button(d, { x: 664, y: 254, w: 104, h: 28 }, "Back", sel === 2);
  };

  // ------------------------------------------------------------ Wingman: live pre-flight (fixed 784x294 geometry, as 3.1.0)
  FIX.live = { t1: "221\u00b0", t2: "268\u00b0", rpm: "6,290", volt: 7.9, runup: "6,225-6,373", tempLimit: "Alarm limit 375\u00b0", voltLimit: "Alarm limit 7.2 V", cyl: 2 };
  S.live = function (d, w, h, lv) {
    var p = d.p, tw = 369;
    C.liveTile(d, 18, 12, tw, 130, lv.cyl === 1 ? "Cylinder" : "Cylinder 1", lv.t1, lv.tempLimit);
    if (lv.cyl === 2) C.liveTile(d, 397, 12, tw, 130, "Cylinder 2", lv.t2, lv.tempLimit);
    d.round(18, 152, tw, 130, 8, p.tile);
    d.label(34, 164, "RPM");
    if (lv.rpm == null) d.text(34, 190, "--", p.sub, "xxl"); else d.number(34, 190, lv.rpm, ["xxl", "xl"], 170, p.text, true);
    d.text(214, 196, "Usual run-up", p.sub, "s");
    d.text(214, 218, lv.runup || "Learning", lv.runup && !/^Learning/.test(lv.runup) ? p.text : p.sub, "std");
    var vc = lv.volt == null ? p.text : lv.volt >= 7.6 ? p.acc : lv.volt >= 7.4 ? p.warn : p.bad;
    C.liveTile(d, 397, 152, tw, 130, "Voltage", lv.volt == null ? null : lv.volt.toFixed(1) + " V", lv.voltLimit, vc);
  };

  // ------------------------------------------------------------ Wingman: post-flight pop-up (an Ethos dialog: approximation)
  FIX.popup = { title: "Flight 143: 3 changes", lines: [
    "Cylinder 2 max temp", "297\u00b0, usual 268 to 276, up 21",
    "Cylinder spread", "74\u00b0, usual 49 to 58, up 18",
    "Full-throttle RPM", "7,290, usual 6,790 to 6,899, up 390", "",
    "Keep watching: warn again if it repeats next flight.",
    "New normal: treat these values as usual from now on."],
    buttons: ["Keep watching", "New normal", "Show details"] };
  S.popup = function (d, w, h, pop) {
    var p = d.p;
    d.c.fillStyle = "rgba(0,0,0,0.45)"; d.c.fillRect(0, 0, w, h);
    var lineH = 20, bw = 540, bh = 40 + pop.lines.length * lineH + 56;
    var bx = Math.floor((w - bw) / 2), by = Math.max(4, Math.floor((h - bh) / 2));
    d.round(bx, by, bw, bh, 6, p.tile);
    d.rect(bx, by + 34, bw, 1, p.grid);
    d.text(bx + 14, by + 8, pop.title, p.text, "sb");
    pop.lines.forEach(function (l, i) { d.text(bx + 14, by + 42 + i * lineH, l, p.text, "s", bw - 28); });
    var bwid = Math.floor((bw - 28 - 2 * 10) / 3);
    pop.buttons.forEach(function (t, i) { C.button(d, { x: bx + 14 + i * (bwid + 10), y: by + bh - 42, w: bwid, h: 30 }, t, i === 0); });
  };

  // ------------------------------------------------------------ mount: one canvas per screen
  function mount(el, w, h, fn, theme) {
    var ratio = Math.max(2, window.devicePixelRatio || 1);
    var cv = document.createElement("canvas");
    cv.width = w * ratio; cv.height = h * ratio;
    cv.style.width = w + "px"; cv.style.height = h + "px"; cv.style.display = "block";
    function draw() {
      var ctx = cv.getContext("2d");
      ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
      var d = new D(ctx, palette(theme));
      d.rect(0, 0, w, h, d.p.bg);
      fn(d, w, h);
    }
    draw();
    el.appendChild(cv);
    if (!theme) new MutationObserver(draw).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
    return cv;
  }
  // A side-by-side card: the 3.1.0 render from the real code, then the redraw from this system.
  // refs: { dark: url, light: url } (either may be missing); the redraw follows the page theme.
  function compare(el, title, w, h, refs, fn, note) {
    refs = refs || {};
    var box = document.createElement("div");
    box.className = "eds-compare";
    var head = document.createElement("div");
    head.className = "eds-title";
    head.textContent = title + "  \u00b7  " + w + " x " + h;
    box.appendChild(head);
    var row = document.createElement("div");
    row.className = "eds-row";
    function cell(cap) {
      var c = document.createElement("figure"); c.className = "eds-cell";
      var fc = document.createElement("figcaption"); fc.textContent = cap; c.appendChild(fc);
      row.appendChild(c); return [c, fc];
    }
    var a = cell(""), slot = document.createElement("div");
    slot.className = "eds-ref"; slot.style.width = w + "px"; slot.style.height = h + "px";
    a[0].appendChild(slot);
    function showRef() {
      var t = themeNow(), url = refs[t];
      slot.textContent = "";
      if (url) {
        a[1].textContent = "Wingman 3.1.0, real paint code (" + t + ")";
        var img = document.createElement("img"); img.src = url; img.width = w; img.height = h; img.alt = title + ", 3.1.0 render";
        slot.appendChild(img);
      } else {
        a[1].textContent = "Wingman 3.1.0: no render of this state in the " + t + " theme";
        var msg = document.createElement("div"); msg.className = "eds-none";
        msg.textContent = refs.dark || refs.light ? "Switch the theme to see the 3.1.0 render." : "The render harness has no picture of this state. The redraw follows the 3.1.0 paint code.";
        slot.appendChild(msg);
      }
    }
    showRef();
    new MutationObserver(showRef).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
    var b = cell("Redrawn from design system v1");
    mount(b[0], w, h, fn);
    box.appendChild(row);
    if (note) { var n = document.createElement("p"); n.className = "eds-note"; n.textContent = note; box.appendChild(n); }
    el.appendChild(box);
  }

  window.EthosDS = { TOKENS: TOKENS, FONTS: FONTS, palette: palette, Draw: D, components: C, screens: S, fixtures: FIX,
    layoutOf: layoutOf, mount: mount, compare: compare, blob: function (id) { return "/_blob/" + id; } };
})();
