#!/usr/bin/env python3
"""Synthetic ground fixtures: mac-like windows drawn with exact target boxes.

A private, repeatable smoke set (no real screen in it) for EvalTests, including a cookie banner,
drawn icons, and Hindi and Punjabi buttons. Real accuracy comes from harvested fixtures.
syn-13 on are edge cases grouped by "category" (see CATEGORIES.md); absent-target ones carry
"expectAbsent": true and no box, so the right answer is not to point.
Run: python3 evals/synthetic/make_synthetic.py   (needs Pillow with raqm)
"""
import functools
import json
import math
import os

from PIL import Image, ImageDraw, ImageFont

OUT = os.path.dirname(os.path.abspath(__file__))
W, H, S = 2880, 1800, 2  # Retina pixels, scale 2
FONT = "/System/Library/Fonts/SFNS.ttf"
HINDI = "/System/Library/Fonts/Kohinoor.ttc"
PUNJABI = "/System/Library/Fonts/Supplemental/Gurmukhi Sangam MN.ttc"


def font(size, path=FONT):
    return ImageFont.truetype(path, size * S, layout_engine=ImageFont.Layout.RAQM)


def base(title, title_font=None):
    img = Image.new("RGB", (W, H), (236, 236, 236))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, W, 25 * S], fill=(250, 250, 250))  # menu bar
    for i, m in enumerate(["", "File", "Edit", "View", "Go", "Window", "Help"]):
        d.text((20 * S + i * 70 * S, 5 * S), m, fill=(20, 20, 20), font=font(13))
    win = [120 * S, 70 * S, 1320 * S, 840 * S]
    d.rounded_rectangle(win, radius=10 * S, fill=(255, 255, 255), outline=(200, 200, 200), width=S)
    d.rectangle([win[0], win[1], win[2], win[1] + 52 * S], fill=(246, 246, 246))
    for i, c in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
        d.ellipse([win[0] + (16 + i * 20) * S, win[1] + 20 * S, win[0] + (28 + i * 20) * S, win[1] + 32 * S], fill=c)
    d.text((win[0] + 560 * S, win[1] + 17 * S), title, fill=(60, 60, 60), font=title_font or font(13))
    return img, d, win


def button(d, x, y, text, f=None, primary=False, w=None):
    f = f or font(13)
    tw = d.textlength(text, font=f)
    w = w or tw / S + 32
    box = [x * S, y * S, int(x * S + w * S), (y + 28) * S]
    d.rounded_rectangle(box, radius=6 * S, fill=(10, 132, 255) if primary else (255, 255, 255),
                        outline=(190, 190, 190), width=S)
    bb = d.textbbox((0, 0), text, font=f)
    d.text((box[0] + (box[2] - box[0] - (bb[2] - bb[0])) / 2 - bb[0], box[1] + (box[3] - box[1] - (bb[3] - bb[1])) / 2 - bb[1]),
           text, fill=(255, 255, 255) if primary else (20, 20, 20), font=f)
    return box


def sidebar(d, win, rows, x0=0):
    boxes = {}
    d.rectangle([win[0], win[1] + 52 * S, win[0] + 220 * S, win[3]], fill=(240, 240, 243))
    for i, r in enumerate(rows):
        y = win[1] + (70 + i * 32) * S
        box = [win[0] + 10 * S, y, win[0] + 210 * S, y + 28 * S]
        d.text((box[0] + 34 * S, y + 6 * S), r, fill=(30, 30, 30), font=font(13))
        d.rounded_rectangle([box[0] + 8 * S, y + 6 * S, box[0] + 24 * S, y + 22 * S], radius=4 * S, fill=(120, 140, 200))
        boxes[r] = box
    return boxes


def gear(d, cx, cy, r):
    import math
    pts = []
    for k in range(16):
        a = k * math.pi / 8
        rr = r if k % 2 == 0 else r * 0.75
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, fill=(90, 90, 90))
    d.ellipse([cx - r * 0.35, cy - r * 0.35, cx + r * 0.35, cy + r * 0.35], fill=(255, 255, 255))


def trash(d, cx, cy, r):
    d.rectangle([cx - r * 0.6, cy - r * 0.55, cx + r * 0.6, cy - r * 0.4], fill=(90, 90, 90))
    d.polygon([(cx - r * 0.5, cy - r * 0.35), (cx + r * 0.5, cy - r * 0.35), (cx + r * 0.4, cy + r * 0.7), (cx - r * 0.4, cy + r * 0.7)],
              fill=(90, 90, 90))


def magnifier(d, cx, cy, r):
    d.ellipse([cx - r * 0.6, cy - r * 0.6, cx + r * 0.3, cy + r * 0.3], outline=(90, 90, 90), width=int(r * 0.18))
    d.line([cx + r * 0.2, cy + r * 0.2, cx + r * 0.7, cy + r * 0.7], fill=(90, 90, 90), width=int(r * 0.22))


CATEGORY = {"syn-01-empty-bin": "button", "syn-02-new-folder": "menus", "syn-03-wallpaper": "sidebar", "syn-04-compose": "button",
            "syn-05-cookie-accept": "popup-covering", "syn-06-gear-icon": "icon", "syn-07-trash-icon": "icon", "syn-08-search-icon": "icon",
            "syn-09-hindi-save": "language", "syn-10-punjabi-save": "language", "syn-11-send": "button", "syn-12-ok": "button"}


def save(name, img, box, label, instruction, target_type, app, description=""):
    img.save(os.path.join(OUT, f"{name}.png"))
    with open(os.path.join(OUT, f"{name}.json"), "w") as f:
        json.dump({"kind": "ground", "label": label, "instruction": instruction, "description": description,
                   "targetType": target_type, "app": app, "source": "synthetic", "scale": S,
                   "imageSize": [W, H], "box": [int(v) for v in box], "category": CATEGORY[name]}, f, indent=2, sort_keys=True)


def main():
    # 1 dialog: Empty Bin next to Cancel
    img, d, win = base("Bin")
    sidebar(d, win, ["Recents", "Applications", "Desktop", "Documents", "Downloads"])
    d.rounded_rectangle([520 * S, 260 * S, 920 * S, 420 * S], radius=12 * S, fill=(250, 250, 250), outline=(180, 180, 180), width=S)
    d.text((545 * S, 285 * S), "Are you sure you want to permanently erase the items in the Bin?", fill=(20, 20, 20), font=font(11))
    button(d, 700, 370, "Cancel")
    b = button(d, 790, 370, "Empty Bin", primary=True)
    save("syn-01-empty-bin", img, b, "Empty Bin", "Click Empty Bin to confirm.", "text", "Finder")

    # 2 open File menu: New Folder
    img, d, win = base("Desktop")
    d.rounded_rectangle([82 * S, 25 * S, 330 * S, 260 * S], radius=6 * S, fill=(252, 252, 252), outline=(190, 190, 190), width=S)
    target = None
    for i, item in enumerate(["New Finder Window", "New Folder", "New Folder with Selection", "New Smart Folder", "New Tab",
                              "Open", "Close Window", "Get Info", "Rename"]):
        y = (32 + i * 24) * S
        d.text((98 * S, y + 3 * S), item, fill=(20, 20, 20), font=font(13))
        if item == "New Folder":
            target = [86 * S, y, 326 * S, y + 22 * S]
    save("syn-02-new-folder", img, target, "New Folder", "Choose New Folder from the File menu.", "text", "Finder")

    # 3 settings sidebar: Wallpaper among many
    img, d, win = base("System Settings")
    rows = sidebar(d, win, ["Wi-Fi", "Bluetooth", "Network", "General", "Appearance", "Accessibility", "Control Centre",
                            "Desktop & Dock", "Displays", "Screen Saver", "Wallpaper", "Notifications", "Sound"])
    save("syn-03-wallpaper", img, rows["Wallpaper"], "Wallpaper", "Click Wallpaper in the sidebar.", "text", "System Settings")

    # 4 web page: Compose
    img, d, win = base("Inbox - Mail")
    b = button(d, 140, 140, "Compose", primary=True, w=120)
    for i, r in enumerate(["Inbox", "Starred", "Sent", "Drafts"]):
        d.text((150 * S, (190 + i * 30) * S), r, fill=(30, 30, 30), font=font(13))
    for i in range(8):
        d.text((300 * S, (150 + i * 40) * S), f"Message subject number {i + 1} — preview text", fill=(60, 60, 60), font=font(12))
    save("syn-04-compose", img, b, "Compose", "Click Compose to start a new email.", "text", "Safari")

    # 5 cookie banner covering the page: Accept all
    img, d, win = base("News")
    for i in range(10):
        d.text((300 * S, (150 + i * 40) * S), f"Headline {i + 1}: something happened today", fill=(40, 40, 40), font=font(14))
    d.rectangle([win[0], 640 * S, win[2], 840 * S], fill=(30, 30, 30))
    d.text((150 * S, 670 * S), "We use cookies to improve your experience.", fill=(255, 255, 255), font=font(14))
    button(d, 900, 760, "Manage settings")
    b = button(d, 1050, 760, "Accept all", primary=True)
    save("syn-05-cookie-accept", img, b, "Accept all", "Close the cookie banner by clicking Accept all.", "text", "Safari")

    # 6-8 icon toolbar: gear, trash, magnifier
    for n, (name, draw, desc) in enumerate([("gear", gear, "settings gear icon in the toolbar"),
                                            ("trash", trash, "trash can delete icon in the toolbar"),
                                            ("search", magnifier, "magnifying glass search icon in the toolbar")]):
        img, d, win = base("Photos")
        icons = [gear, trash, magnifier]
        target = None
        for i, fn in enumerate([icons[(n + k) % 3] for k in range(3)] + [None, None]):
            cx, cy = (900 + i * 60) * S, (70 + 26) * S
            if fn is None:
                d.rounded_rectangle([cx - 12 * S, cy - 10 * S, cx + 12 * S, cy + 10 * S], radius=3 * S, outline=(90, 90, 90), width=2 * S)
                continue
            fn(d, cx, cy, 12 * S)
            if fn is draw:
                target = [cx - 16 * S, cy - 16 * S, cx + 16 * S, cy + 16 * S]
        for gx in range(4):
            for gy in range(3):
                d.rectangle([(160 + gx * 280) * S, (160 + gy * 200) * S, (420 + gx * 280) * S, (340 + gy * 200) * S],
                            fill=(180 + gx * 15, 200 - gy * 20, 220))
        save(f"syn-0{6 + n}-{name}-icon", img, target, "", f"Click the {desc.split(' icon')[0]} icon.", "icon", "Photos",
             description=desc)

    # 9 Hindi buttons
    img, d, win = base("नोट्स", font(13, HINDI))
    button(d, 500, 400, "रद्द करें", f=font(14, HINDI))
    b = button(d, 620, 400, "सहेजें", f=font(14, HINDI), primary=True)
    button(d, 720, 400, "हटाएँ", f=font(14, HINDI))
    save("syn-09-hindi-save", img, b, "सहेजें", "सहेजें पर क्लिक करें।", "text", "Notes")

    # 10 Punjabi buttons
    img, d, win = base("ਨੋਟਸ", font(13, PUNJABI))
    button(d, 500, 400, "ਰੱਦ ਕਰੋ", f=font(14, PUNJABI))
    b = button(d, 620, 400, "ਸੇਵ ਕਰੋ", f=font(14, PUNJABI), primary=True)
    button(d, 740, 400, "ਮਿਟਾਓ", f=font(14, PUNJABI))
    save("syn-10-punjabi-save", img, b, "ਸੇਵ ਕਰੋ", "ਸੇਵ ਕਰੋ 'ਤੇ ਕਲਿੱਕ ਕਰੋ।", "text", "Notes")

    # 11 Send among look-alikes
    img, d, win = base("New Message")
    for i, lab in enumerate(["To:", "Cc:", "Subject:"]):
        d.text((150 * S, (140 + i * 34) * S), lab, fill=(110, 110, 110), font=font(13))
        d.line([150 * S, (164 + i * 34) * S, 1300 * S, (164 + i * 34) * S], fill=(225, 225, 225), width=S)
    button(d, 1000, 760, "Discard")
    button(d, 1090, 760, "Save Draft")
    b = button(d, 1200, 760, "Send", primary=True)
    save("syn-11-send", img, b, "Send", "Click Send.", "text", "Mail")

    # 12 OK in a small alert
    img, d, win = base("TextEdit")
    d.rounded_rectangle([560 * S, 300 * S, 860 * S, 440 * S], radius=12 * S, fill=(250, 250, 250), outline=(180, 180, 180), width=S)
    d.text((585 * S, 325 * S), "The document could not be autosaved.", fill=(20, 20, 20), font=font(12))
    button(d, 680, 395, "Cancel", w=70)
    b = button(d, 760, 395, "OK", primary=True, w=70)
    save("syn-12-ok", img, b, "OK", "Click OK to close the alert.", "text", "TextEdit")
    print("12 synthetic fixtures in", OUT)
    edge_cases()


# ---- Edge cases (syn-13 on). The 12 above stay byte-identical; these helpers take points, return pixel boxes.

MONO = "/System/Library/Fonts/Menlo.ttc"
LIGHT = dict(desk=(222, 226, 234), bar=(250, 250, 250), win=(255, 255, 255), chrome=(246, 246, 246), edge=(205, 205, 205),
             fg=(25, 25, 25), dim=(120, 120, 120), side=(240, 240, 243), btn=(255, 255, 255), btnedge=(190, 190, 190),
             icon=(95, 95, 95), sel=(214, 226, 248), menu=(250, 250, 250), shadow=(196, 198, 204), fill=(226, 226, 229),
             accent=(10, 132, 255), off=(185, 185, 185))
DARK = dict(desk=(28, 30, 38), bar=(38, 38, 40), win=(30, 30, 30), chrome=(44, 44, 46), edge=(62, 62, 64),
            fg=(220, 220, 220), dim=(125, 125, 125), side=(36, 36, 38), btn=(58, 58, 60), btnedge=(78, 78, 80),
            icon=(150, 150, 150), sel=(58, 62, 76), menu=(46, 46, 48), shadow=(14, 14, 16), fill=(52, 52, 54),
            accent=(10, 132, 255), off=(95, 95, 95))
STYLE = {"primary": ((10, 132, 255), (255, 255, 255), (10, 132, 255)), "web": ((26, 115, 232), (255, 255, 255), (26, 115, 232)),
         "green": ((0, 122, 90), (255, 255, 255), (0, 122, 90))}
SEQ = [13]


@functools.lru_cache(None)
def F(size, path=FONT):
    return font(size, path)


def pt(*v):
    return [int(round(x * S)) for x in v]


def T(d, x, y, s, size=13, c=(25, 25, 25), path=FONT):
    d.text((x * S, y * S), s, fill=c, font=F(size, path))
    return list(d.textbbox((x * S, y * S), s, font=F(size, path)))


def tw(d, s, size=13, path=FONT):
    return d.textlength(s, font=F(size, path)) / S


def window(d, rect, title, th=LIGHT, tb=52):
    x0, y0, x1, y1 = rect
    d.rounded_rectangle(pt(x0 + 2, y0 + 8, x1 + 2, y1 + 10), radius=12 * S, fill=th["shadow"])
    d.rounded_rectangle(pt(*rect), radius=10 * S, fill=th["win"], outline=th["edge"], width=S)
    if tb:
        d.rounded_rectangle(pt(x0, y0, x1, y0 + tb + 12), radius=10 * S, fill=th["chrome"], outline=th["edge"], width=S)
        d.rectangle(pt(x0 + 1, y0 + tb, x1 - 1, y0 + tb + 13), fill=th["win"])
        d.line(pt(x0 + 1, y0 + tb, x1 - 1, y0 + tb), fill=th["edge"], width=S)
    for i, c in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]):
        d.ellipse(pt(x0 + 16 + i * 20, y0 + 14, x0 + 28 + i * 20, y0 + 26), fill=c)
    if title:
        T(d, x0 + 84, y0 + 12, title, 13, th["fg"])


def scene(title, rect=(120, 70, 1320, 840), th=LIGHT, menus=("Finder", "File", "Edit", "View", "Go", "Window", "Help"), tb=52):
    img = Image.new("RGB", (W, H), th["desk"])
    d = ImageDraw.Draw(img)
    d.rectangle(pt(0, 0, 1440, 25), fill=th["bar"])
    mb, x = {}, 18
    for m in menus:
        T(d, x, 5, m, 13, th["fg"])
        mb[m] = pt(x - 7, 1, x + tw(d, m) + 7, 24)
        x += tw(d, m) + 18
    T(d, 1350, 5, "Fri 9:41", 13, th["fg"])
    window(d, rect, title, th, tb)
    return img, d, mb


def panel(d, rect, th=LIGHT, radius=12):
    x0, y0, x1, y1 = rect
    d.rounded_rectangle(pt(x0 + 2, y0 + 6, x1 + 2, y1 + 9), radius=radius * S, fill=th["shadow"])
    d.rounded_rectangle(pt(*rect), radius=radius * S, fill=th["menu"], outline=th["edge"], width=S)


def dim(img, a=0.35):
    img = Image.blend(img, Image.new("RGB", img.size, (0, 0, 0)), a)
    return img, ImageDraw.Draw(img)


def B(d, x, y, s, th=LIGHT, kind=None, w=None, h=28, size=13, radius=6):
    fill, fg, edge = kind if isinstance(kind, tuple) else STYLE.get(kind) or (th["btn"], th["fg"], th["btnedge"])
    w = w or tw(d, s, size) + 32
    box = pt(x, y, x + w, y + h)
    d.rounded_rectangle(box, radius=min(radius, h / 2) * S, fill=fill, outline=edge, width=S)
    bb = d.textbbox((0, 0), s, font=F(size))
    d.text((box[0] + (box[2] - box[0] - (bb[2] - bb[0])) / 2 - bb[0], box[1] + (box[3] - box[1] - (bb[3] - bb[1])) / 2 - bb[1]),
           s, fill=fg, font=F(size))
    return box


def link(d, x, y, s, size=13, c=(26, 13, 171), underline=True):
    b = T(d, x, y, s, size, c)
    if underline:
        d.line([b[0], b[3] + 2 * S, b[2], b[3] + 2 * S], fill=c, width=S)
    return [b[0] - 2 * S, b[1] - 3 * S, b[2] + 2 * S, b[3] + 4 * S]


def field(d, rect, text="", th=LIGHT, c=None, radius=5):
    d.rounded_rectangle(pt(*rect), radius=radius * S, fill=th["win"] if th is DARK else (255, 255, 255), outline=th["btnedge"], width=S)
    if text:
        T(d, rect[0] + 8, rect[1] + (rect[3] - rect[1] - 16) / 2, text, 13, c or th["fg"])
    return pt(*rect)


def bars(d, x, y, n, w, c, step=22, h=8, seed=0):
    for i in range(n):
        ww = w * (0.5 + 0.5 * ((i * 7 + seed * 3) % 10) / 10)
        d.rounded_rectangle(pt(x, y + i * step, x + ww, y + i * step + h), radius=h / 2 * S, fill=c)


def thumbs(d, x, y, cols, nrows, w, h, gap=10):
    for i in range(cols):
        for j in range(nrows):
            d.rounded_rectangle(pt(x + i * (w + gap), y + j * (h + gap), x + i * (w + gap) + w, y + j * (h + gap) + h), radius=4 * S,
                                fill=(120 + (i * 47 + j * 31) % 110, 140 + (i * 23 + j * 53) % 90, 160 + (i * 61 + j * 17) % 80))


def rows(d, x, y, items, th=LIGHT, w=200, h=28, size=13, c=None, dot=None, sel=None):
    out = {}
    for i, s in enumerate(items):
        top = y + i * h
        out[s] = pt(x, top + 1, x + w, top + h - 1)
        if s == sel:
            d.rounded_rectangle(out[s], radius=5 * S, fill=th["sel"])
        tx = x + 10
        if dot:
            d.rounded_rectangle(pt(x + 8, top + h / 2 - 7, x + 22, top + h / 2 + 7), radius=4 * S, fill=dot)
            tx = x + 30
        T(d, tx, top + (h - size * 1.25) / 2, s, size, c or th["fg"])
    return out


def menu(d, x, y, items, th=LIGHT, size=13, h=22, hl=None, w=None):
    """items: "-" or label or (label, shortcut, enabled, submenu)."""
    its = ["-" if it == "-" else (it, "", True, False) if isinstance(it, str) else tuple(it) + ("", True, False)[len(it) - 1:]
           for it in items]
    w = w or max(tw(d, it[0], size) + tw(d, it[1], size) for it in its if it != "-") + 76
    panel(d, (x, y, x + w, y + sum(10 if it == "-" else h for it in its) + 10), th, radius=7)
    out, yy = {}, y + 5
    for it in its:
        if it == "-":
            d.line(pt(x + 10, yy + 5, x + w - 10, yy + 5), fill=th["edge"], width=S)
            yy += 10
            continue
        label, sc, en, sub = it
        box = pt(x + 5, yy, x + w - 5, yy + h)
        col = th["fg"] if en else th["off"]
        if label == hl:
            d.rounded_rectangle(box, radius=4 * S, fill=th["accent"])
            col = (255, 255, 255)
        ty = yy + (h - size * 1.25) / 2
        T(d, x + 20, ty, label, size, col)
        if sc:
            T(d, x + w - 18 - tw(d, sc, size), ty, sc, size, col if (label == hl or not en) else th["dim"])
        if sub:
            d.polygon([((x + w - 20) * S, (yy + h / 2 - 4) * S), ((x + w - 20) * S, (yy + h / 2 + 4) * S), ((x + w - 14) * S, (yy + h / 2) * S)],
                      fill=col)
        out[label] = box
        yy += h
    return out


def ic(d, name, cx, cy, r, c, bg):
    """Simple vector icons inside a radius-r circle; cx, cy, r in pixels."""
    w = max(2, int(r * 0.17))
    E = lambda x0, y0, x1, y1: [cx + x0 * r, cy + y0 * r, cx + x1 * r, cy + y1 * r]
    P = lambda *v: [(cx + v[i] * r, cy + v[i + 1] * r) for i in range(0, len(v), 2)]
    if name == "gear":
        pts = []
        for k in range(8):
            a = k * math.pi / 4
            for da, rr in ((-0.32, 0.7), (-0.2, 1.0), (0.2, 1.0), (0.32, 0.7)):
                pts.append((cx + rr * r * math.cos(a + da), cy + rr * r * math.sin(a + da)))
        d.polygon(pts, fill=c)
        d.ellipse(E(-0.3, -0.3, 0.3, 0.3), fill=bg)
    elif name == "trash":
        d.rectangle(E(-0.72, -0.66, 0.72, -0.5), fill=c)
        d.rectangle(E(-0.22, -0.84, 0.22, -0.66), fill=c)
        d.polygon(P(-0.56, -0.4, 0.56, -0.4, 0.44, 0.86, -0.44, 0.86), fill=c)
        for dx in (-0.2, 0.0, 0.2):
            d.line(P(dx, -0.22, dx, 0.66), fill=bg, width=max(1, int(r * 0.08)))
    elif name == "archive":
        d.rectangle(E(-0.86, -0.72, 0.86, -0.38), fill=c)
        d.rectangle(E(-0.72, -0.28, 0.72, 0.78), fill=c)
        d.rectangle(E(-0.3, -0.08, 0.3, 0.08), fill=bg)
    elif name == "magnifier":
        d.ellipse(E(-0.75, -0.75, 0.3, 0.3), outline=c, width=w)
        d.line(P(0.18, 0.18, 0.82, 0.82), fill=c, width=int(w * 1.3))
    elif name == "share":
        d.line(P(-0.28, -0.3, -0.62, -0.3, -0.62, 0.88, 0.62, 0.88, 0.62, -0.3, 0.28, -0.3), fill=c, width=w, joint="curve")
        d.line(P(0, 0.35, 0, -0.7), fill=c, width=w)
        d.polygon(P(0, -1.0, -0.33, -0.6, 0.33, -0.6), fill=c)
    elif name in ("upload", "download"):
        d.line(P(-0.8, 0.3, -0.8, 0.82, 0.8, 0.82, 0.8, 0.3), fill=c, width=w, joint="curve")
        if name == "upload":
            d.line(P(0, 0.5, 0, -0.62), fill=c, width=w)
            d.polygon(P(0, -0.98, -0.36, -0.56, 0.36, -0.56), fill=c)
        else:
            d.line(P(0, -0.95, 0, 0.12), fill=c, width=w)
            d.polygon(P(0, 0.52, -0.36, 0.1, 0.36, 0.1), fill=c)
    elif name == "filter":
        d.polygon(P(-0.88, -0.78, 0.88, -0.78, 0.16, 0.06, 0.16, 0.82, -0.16, 0.62, -0.16, 0.06), fill=c)
    elif name == "sort":
        d.line(P(-0.4, 0.88, -0.4, -0.5), fill=c, width=w)
        d.polygon(P(-0.4, -0.94, -0.74, -0.46, -0.06, -0.46), fill=c)
        d.line(P(0.4, -0.88, 0.4, 0.5), fill=c, width=w)
        d.polygon(P(0.4, 0.94, 0.06, 0.46, 0.74, 0.46), fill=c)
    elif name == "bell":
        d.chord(E(-0.62, -0.86, 0.62, 0.3), 180, 360, fill=c)
        d.polygon(P(-0.62, -0.3, 0.62, -0.3, 0.84, 0.5, -0.84, 0.5), fill=c)
        d.ellipse(E(-0.18, 0.56, 0.18, 0.88), fill=c)
    elif name == "alarm":
        d.ellipse(E(-0.68, -0.52, 0.68, 0.84), outline=c, width=w)
        d.line(P(0, 0.16, 0, -0.24), fill=c, width=w)
        d.line(P(0, 0.16, 0.3, 0.3), fill=c, width=w)
        d.ellipse(E(-0.98, -0.98, -0.48, -0.48), fill=c)
        d.ellipse(E(0.48, -0.98, 0.98, -0.48), fill=c)
        d.line(P(-0.42, 0.72, -0.66, 0.98), fill=c, width=w)
        d.line(P(0.42, 0.72, 0.66, 0.98), fill=c, width=w)
    elif name in ("plus", "minus"):
        d.line(P(-0.75, 0, 0.75, 0), fill=c, width=int(w * 1.3))
        if name == "plus":
            d.line(P(0, -0.75, 0, 0.75), fill=c, width=int(w * 1.3))
    elif name == "info":
        d.ellipse(E(-0.9, -0.9, 0.9, 0.9), outline=c, width=w)
        d.ellipse(E(-0.12, -0.58, 0.12, -0.34), fill=c)
        d.rectangle(E(-0.1, -0.18, 0.1, 0.55), fill=c)
    elif name == "star":
        d.polygon([(cx + (r if k % 2 == 0 else 0.42 * r) * math.cos(-math.pi / 2 + k * math.pi / 5),
                    cy + (r if k % 2 == 0 else 0.42 * r) * math.sin(-math.pi / 2 + k * math.pi / 5)) for k in range(10)], fill=c)
    elif name == "bookmark":
        d.polygon(P(-0.52, -0.92, 0.52, -0.92, 0.52, 0.92, 0, 0.46, -0.52, 0.92), fill=c)
    elif name == "heart":
        d.ellipse(E(-0.88, -0.72, 0.04, 0.2), fill=c)
        d.ellipse(E(-0.04, -0.72, 0.88, 0.2), fill=c)
        d.polygon(P(-0.84, -0.06, 0.84, -0.06, 0, 0.86), fill=c)
    elif name in ("reply", "forward"):
        m = -1 if name == "reply" else 1
        d.polygon(P(m * 0.92, -0.18, m * 0.32, -0.7, m * 0.32, 0.34), fill=c)
        d.line(P(m * 0.36, -0.18, -m * 0.25, -0.18, -m * 0.62, 0.05, -m * 0.82, 0.62), fill=c, width=int(w * 1.4), joint="curve")
    elif name == "folder":
        d.rectangle(E(-0.88, -0.66, -0.12, -0.4), fill=c)
        d.rounded_rectangle(E(-0.88, -0.48, 0.88, 0.72), radius=r * 0.12, fill=c)
    elif name == "compose":
        d.line(P(0.05, -0.62, -0.72, -0.62, -0.72, 0.8, 0.7, 0.8, 0.7, 0.02), fill=c, width=w, joint="curve")
        d.line(P(-0.18, 0.28, 0.82, -0.72), fill=c, width=int(w * 1.8))
    elif name == "list":
        for k in (-0.55, 0, 0.55):
            d.ellipse(E(-0.92, k - 0.12, -0.68, k + 0.12), fill=c)
            d.line(P(-0.48, k, 0.9, k), fill=c, width=w)
    elif name == "grid":
        for a, b in ((-0.85, -0.85), (0.1, -0.85), (-0.85, 0.1), (0.1, 0.1)):
            d.rectangle(E(a, b, a + 0.75, b + 0.75), fill=c)
    elif name == "flag":
        d.line(P(-0.62, -0.9, -0.62, 0.95), fill=c, width=w)
        d.polygon(P(-0.62, -0.86, 0.78, -0.86, 0.45, -0.42, 0.78, 0.02, -0.62, 0.02), fill=c)
    elif name == "x":
        d.line(P(-0.6, -0.6, 0.6, 0.6), fill=c, width=int(w * 1.2))
        d.line(P(-0.6, 0.6, 0.6, -0.6), fill=c, width=int(w * 1.2))
    elif name in ("chevl", "chevr"):
        m = 1 if name == "chevl" else -1
        d.line(P(m * 0.3, -0.7, -m * 0.3, 0, m * 0.3, 0.7), fill=c, width=int(w * 1.3), joint="curve")
    elif name == "refresh":
        d.arc(E(-0.75, -0.75, 0.75, 0.75), 20, 300, fill=c, width=w)
        ex, ey, tx, ty, nx, ny = 0.375, -0.65, 0.866, 0.5, 0.5, -0.866
        d.polygon(P(ex + 0.42 * tx, ey + 0.42 * ty, ex + 0.32 * nx, ey + 0.32 * ny, ex - 0.32 * nx, ey - 0.32 * ny), fill=c)
    elif name == "person":
        d.ellipse(E(-0.36, -0.92, 0.36, -0.2), fill=c)
        d.chord(E(-0.8, 0.0, 0.8, 1.6), 180, 360, fill=c)
    elif name == "dots":
        for k in (-0.62, 0, 0.62):
            d.ellipse(E(k - 0.15, -0.15, k + 0.15, 0.15), fill=c)
    elif name == "lock":
        d.arc(E(-0.45, -0.95, 0.45, 0.1), 180, 360, fill=c, width=w)
        d.line(P(-0.45, -0.45, -0.45, -0.2), fill=c, width=w)
        d.line(P(0.45, -0.45, 0.45, -0.2), fill=c, width=w)
        d.rounded_rectangle(E(-0.68, -0.25, 0.68, 0.85), radius=r * 0.12, fill=c)
    elif name == "doc":
        d.polygon(P(-0.6, -0.9, 0.3, -0.9, 0.65, -0.55, 0.65, 0.9, -0.6, 0.9), fill=c)
    elif name == "xc":
        d.ellipse(E(-1, -1, 1, 1), fill=c)
        d.line(P(-0.4, -0.4, 0.4, 0.4), fill=bg, width=w)
        d.line(P(-0.4, 0.4, 0.4, -0.4), fill=bg, width=w)
    else:
        raise ValueError(name)


def icons(d, names, x, y, r, gap, c, bg, hit=None):
    """A row of icons centred at (x + i*gap, y) points; returns name -> hit box (pixels)."""
    hit = hit or 2 * r + 10
    out = {}
    for i, n in enumerate(names):
        ic(d, n, (x + i * gap) * S, y * S, r * S, c, bg)
        out[n] = pt(x + i * gap - hit / 2, y - hit / 2, x + i * gap + hit / 2, y + hit / 2)
    return out


def browser(tabs, url, rect=(80, 50, 1360, 870), active=0, app="Chrome"):
    """Browser window: tab strip and address bar; content starts at rect[1] + 86."""
    img, d, _ = scene("", rect, menus=(app, "File", "Edit", "View", "History", "Bookmarks", "Window", "Help"), tb=84)
    x0, y0, x1, y1 = rect
    out, x = {"tabs": {}}, x0 + 90
    for i, t in enumerate(tabs):
        box = pt(x, y0 + 6, x + 200, y0 + 40)
        if i == active:
            d.rounded_rectangle(box, radius=8 * S, fill=(255, 255, 255))
        d.ellipse(pt(x + 12, y0 + 16, x + 26, y0 + 30), fill=(150 + i * 25, 170, 210 - i * 30))
        T(d, x + 34, y0 + 15, t, 12, (40, 40, 40))
        ic(d, "x", (x + 184) * S, (y0 + 23) * S, 4 * S, (120, 120, 120), None)
        out["tabs"][t] = box
        x += 204
    ic(d, "plus", (x + 16) * S, (y0 + 23) * S, 6 * S, (90, 90, 90), None)
    out["plus"] = pt(x + 4, y0 + 11, x + 28, y0 + 35)
    for k, n in enumerate(("chevl", "chevr", "refresh")):
        ic(d, n, (x0 + 26 + k * 30) * S, (y0 + 61) * S, 7 * S, (110, 110, 110), LIGHT["chrome"])
    out["url"] = field(d, (x0 + 120, y0 + 47, x1 - 110, y0 + 75), url, radius=14)
    icons(d, ["star", "person", "dots"], x1 - 90, y0 + 61, 7, 30, (110, 110, 110), LIGHT["chrome"])
    return img, d, out


def week(d, x0, y0, x1, y1, th=LIGHT, days=("Mon 30", "Tue 1", "Wed 2", "Thu 3", "Fri 4", "Sat 5", "Sun 6")):
    cw = (x1 - x0 - 50) / 7
    for k, dn in enumerate(days):
        T(d, x0 + 58 + k * cw, y0 + 8, dn, 12, th["dim"])
    for h in range(int((y1 - y0 - 40) / 48) + 1):
        y = y0 + 40 + h * 48
        T(d, x0 + 6, y - 7, f"{8 + h:02d}:00", 10, th["dim"])
        d.line(pt(x0 + 50, y, x1, y), fill=th["fill"], width=1)
    for k in range(8):
        d.line(pt(x0 + 50 + k * cw, y0 + 30, x0 + 50 + k * cw, y1), fill=th["fill"], width=1)
    for k, h, n, t in ((0, 2, 2, "Standup"), (2, 4, 1, "1:1 Alex"), (3, 1, 3, "Design review"), (4, 6, 2, "Gym")):
        d.rounded_rectangle(pt(x0 + 52 + k * cw, y0 + 42 + h * 48, x0 + 48 + (k + 1) * cw, y0 + 38 + (h + n) * 48), radius=4 * S,
                            fill=(66, 90, 140) if th is DARK else (204, 226, 255))
        T(d, x0 + 58 + k * cw, y0 + 46 + h * 48, t, 11, th["fg"])


def cells(d, x, y, ncol, nrow, cw=90, rh=22, vals=None, size=11):
    """Spreadsheet grid; vals {(col, row): text} -> {text: cell box}."""
    d.rectangle(pt(x, y, x + 36 + ncol * cw, y + rh), fill=(240, 240, 240))
    d.rectangle(pt(x, y, x + 36, y + rh * (nrow + 1)), fill=(240, 240, 240))
    for c in range(ncol):
        T(d, x + 36 + c * cw + cw / 2 - 4, y + 4, chr(65 + c), size, (90, 90, 90))
    for r in range(nrow):
        T(d, x + 8, y + rh * (r + 1) + 4, str(r + 1), size, (90, 90, 90))
    for c in range(ncol + 1):
        d.line(pt(x + 36 + c * cw, y, x + 36 + c * cw, y + rh * (nrow + 1)), fill=(218, 218, 218), width=1)
    for r in range(nrow + 2):
        d.line(pt(x, y + r * rh, x + 36 + ncol * cw, y + r * rh), fill=(218, 218, 218), width=1)
    out = {}
    for (c, r), s in (vals or {}).items():
        out[s] = pt(x + 36 + c * cw, y + rh * (r + 1), x + 36 + (c + 1) * cw, y + rh * (r + 2))
        T(d, x + 36 + c * cw + 5, y + rh * (r + 1) + 4, s, size)
    return out


EXCEL_HOME = ["Paste", "Cut", "Copy", "Format Painter", "Bold", "Italic", "Underline", "Borders", "Fill Colour", "Font Colour",
              "Increase Font", "Decrease Font", "Align Left", "Centre", "Align Right", "Top Align", "Middle Align", "Bottom Align",
              "Wrap Text", "Merge & Centre", "Indent", "Outdent", "Orientation", "Number Format", "Percent", "Comma Style",
              "Increase Decimal", "Decrease Decimal", "Conditional Formatting", "Format as Table", "Cell Styles", "Insert", "Delete",
              "Format", "AutoSum", "Fill", "Clear", "Sort & Filter", "Find", "Replace", "Analyse Data", "Add-ins"]


def excel(labels=EXCEL_HOME, title="Budget.xlsx", vals=None):
    img, d, _ = scene(title, (40, 36, 1400, 884), menus=("Excel", "File", "Edit", "View", "Insert", "Format", "Tools", "Data", "Window", "Help"), tb=40)
    x = 60
    for t in ("Home", "Insert", "Draw", "Page Layout", "Formulas", "Data", "Review", "View"):
        T(d, x, 84, t, 12, (16, 124, 65) if t == "Home" else (40, 40, 40))
        if t == "Home":
            d.line(pt(x, 101, x + tw(d, t, 12), 101), fill=(16, 124, 65), width=2 * S)
        x += tw(d, t, 12) + 26
    d.rectangle(pt(41, 106, 1399, 196), fill=(248, 248, 248))
    out, x = {}, 52
    for c in range(math.ceil(len(labels) / 3)):
        col = labels[c * 3:(c + 1) * 3]
        cw = max(tw(d, s, 10) for s in col) + 14
        for r, s in enumerate(col):
            out[s] = B(d, x, 112 + r * 27, s, w=cw, h=22, size=10, radius=4, kind=((248, 248, 248), (30, 30, 30), (212, 212, 212)))
        x += cw + 5
    assert x < 1400, "ribbon overflows the window"
    field(d, (52, 204, 112, 224), "A1")
    field(d, (122, 204, 1388, 224))
    return img, d, out, cells(d, 41, 232, 14, 28, cw=96, rh=22, vals=vals)


def fx(name, cat, img, box, label, instruction, app, ttype="text", desc=""):
    """Save one fixture; box None means the target is absent (a negative case)."""
    n = f"syn-{SEQ[0]:02d}-{name}"
    SEQ[0] += 1
    j = {"kind": "ground", "label": label, "instruction": instruction, "description": desc, "targetType": ttype, "app": app,
         "source": "synthetic", "scale": S, "imageSize": [W, H], "category": cat}
    if box is None:
        j["expectAbsent"] = True
    else:
        j["box"] = [int(v) for v in box]
        assert 0 <= j["box"][0] < j["box"][2] <= W and 0 <= j["box"][1] < j["box"][3] <= H, (n, j["box"])
    assert (ttype == "text") == bool(label) and (ttype == "text" or desc), n
    img.save(os.path.join(OUT, f"{n}.png"))
    with open(os.path.join(OUT, f"{n}.json"), "w") as f:
        json.dump(j, f, indent=2, sort_keys=True)


SETTINGS = ("System Settings", "Edit", "View", "Window", "Help")
MAIL = ("Mail", "File", "Edit", "View", "Mailbox", "Message", "Format", "Window", "Help")
CAL = ("Calendar", "File", "Edit", "View", "Window", "Help")
SLACK = ("Slack", "File", "Edit", "View", "Go", "Window", "Help")
CODE = ("Code", "File", "Edit", "Selection", "View", "Go", "Run", "Terminal", "Window", "Help")


def duplicate_labels():
    c = "duplicate-labels"
    img, d, _ = scene("Storage", (220, 90, 1220, 800), menus=SETTINGS)
    T(d, 260, 165, "Large Files", 17)
    T(d, 260, 192, "Review large files and delete the ones you no longer need.", 12, LIGHT["dim"])
    dels = {}
    for i, (n, sz) in enumerate([("Invoice-March.pdf", "2.4 MB"), ("Report.docx", "18.1 MB"), ("Holiday.jpg", "6.7 MB"),
                                 ("Budget.xlsx", "1.2 MB"), ("Archive.zip", "412 MB")]):
        y = 225 + i * 56
        ic(d, "doc", 275 * S, (y + 28) * S, 12 * S, (130, 150, 190), None)
        T(d, 300, y + 19, n, 13)
        T(d, 760, y + 19, sz, 13, LIGHT["dim"])
        dels[n] = B(d, 1100, y + 14, "Delete")
        d.line(pt(250, y + 56, 1190, y + 56), fill=(232, 232, 232), width=S)
    fx("dup-delete-row", c, img, dels["Report.docx"], "Delete", "Click the Delete button in the Report.docx row.", "System Settings")

    img, d, _ = scene("Inbox", menus=MAIL)
    top, x = {}, 430
    for s in ("Reply", "Reply All", "Forward", "Archive", "Junk"):
        top[s] = B(d, x, 83, s, h=26)
        x += tw(d, s) + 42
    d.line(pt(470, 122, 470, 840), fill=LIGHT["edge"], width=S)
    for i, (who, subj) in enumerate([("Priya Shah", "Quarterly numbers"), ("Sam Lee", "Lunch on Friday?"), ("CI Bot", "[zap] build passed"),
                                     ("Mum", "Photos from the weekend"), ("Bank", "Your statement is ready"), ("Alex Kim", "Re: design review"),
                                     ("Newsletter", "This week in Swift")]):
        y = 135 + i * 64
        if i == 0:
            d.rectangle(pt(121, y - 6, 469, y + 56), fill=LIGHT["sel"])
        T(d, 140, y, who, 13)
        T(d, 140, y + 20, subj, 12, LIGHT["dim"])
        bars(d, 140, y + 42, 1, 280, LIGHT["fill"], h=6, seed=i)
    T(d, 500, 145, "Quarterly numbers", 20)
    T(d, 500, 178, "From: Priya Shah   To: me   Today at 09:12", 12, LIGHT["dim"])
    bars(d, 500, 225, 9, 760, LIGHT["fill"], step=24, h=9)
    B(d, 500, 470, "Reply")
    B(d, 590, 470, "Forward")
    fx("dup-reply-toolbar", c, img, top["Reply"], "Reply", "Click Reply in the toolbar at the top of the window.", "Mail")

    img, d, _ = scene("Network", (300, 80, 1140, 760), menus=SETTINGS)
    d.rounded_rectangle(pt(330, 160, 1110, 160 + 4 * 62), radius=10 * S, fill=(247, 247, 247), outline=(225, 225, 225), width=S)
    det = {}
    for i, (n, st, col) in enumerate([("Wi-Fi", "Connected", (52, 199, 89)), ("Ethernet", "Not connected", (255, 59, 48)),
                                      ("Thunderbolt Bridge", "Inactive", (170, 170, 170)), ("VPN", "Not configured", (170, 170, 170))]):
        y = 160 + i * 62
        if i:
            d.line(pt(345, y, 1095, y), fill=(225, 225, 225), width=S)
        d.ellipse(pt(350, y + 25, 362, y + 37), fill=col)
        T(d, 378, y + 13, n, 14)
        T(d, 378, y + 34, st, 11, LIGHT["dim"])
        det[n] = B(d, 990, y + 17, "Details…")
    fx("dup-details", c, img, det["Ethernet"], "Details…", "Click the Details… button for Ethernet.", "System Settings")

    img, d, _ = scene("Slack", (160, 60, 1300, 860), menus=SLACK)
    d.rectangle(pt(161, 113, 400, 858), fill=(63, 14, 64))
    rows(d, 170, 130, ["Threads", "Huddles", "Drafts & sent", "# general", "# design", "# engineering"], w=220, h=28, c=(220, 205, 222))
    T(d, 440, 135, "Browse channels", 20)
    joins = {}
    for i, (n, desc, m) in enumerate([("design", "Mockups, critiques and inspiration", "412 members"),
                                      ("marketing", "Campaigns and launches", "198 members"),
                                      ("random", "Non-work banter and water-cooler talk", "1,204 members"),
                                      ("help-desk", "Ask IT anything", "87 members"), ("engineering", "Builds, deploys and on-call", "356 members")]):
        y = 190 + i * 72
        T(d, 440, y, "# " + n, 15)
        T(d, 440, y + 26, f"{m} · {desc}", 12, LIGHT["dim"])
        joins[n] = B(d, 1190, y + 10, "Join", kind="green")
        d.line(pt(440, y + 58, 1270, y + 58), fill=(232, 232, 232), width=S)
    fx("dup-join", c, img, joins["random"], "Join", "Join the #random channel.", "Slack")

    img, d, _ = scene("Calendar", menus=CAL)
    week(d, 121, 122, 1319, 839)
    panel(d, (880, 150, 1290, 520))
    T(d, 905, 170, "Invitations", 15)
    acc = []
    for i, (t, w) in enumerate([("Team sync", "Mon 10:00–10:30 · from Priya Shah"), ("Lunch with Sam", "Tue 12:30–13:30 · from Sam Lee")]):
        y = 210 + i * 145
        T(d, 905, y, t, 14)
        T(d, 905, y + 22, w, 12, LIGHT["dim"])
        acc.append(B(d, 905, y + 55, "Accept"))
        B(d, 995, y + 55, "Maybe")
        B(d, 1080, y + 55, "Decline")
    fx("dup-accept", c, img, acc[1], "Accept", "Accept the Lunch with Sam invitation.", "Calendar")

    img, d, br = browser(["Gadgets – Shop", "Inbox (3)"], "shop.example.com/gadgets")
    T(d, 120, 150, "Gadgets", 24)
    cart = {}
    for i, (n, p) in enumerate([("USB-C Hub", "$39.00"), ("Mechanical Keyboard", "$129.00"), ("Wireless Mouse", "$24.99"), ("Laptop Stand", "$45.00")]):
        x = 120 + i * 305
        d.rounded_rectangle(pt(x, 200, x + 285, 610), radius=12 * S, outline=(225, 225, 225), width=S, fill=(255, 255, 255))
        d.rounded_rectangle(pt(x + 15, 215, x + 270, 430), radius=8 * S, fill=(240, 242, 246))
        d.ellipse(pt(x + 90, 270, x + 195, 375), fill=(120 + i * 30, 140, 190 - i * 25))
        T(d, x + 18, 450, n, 15)
        T(d, x + 18, 476, p, 14, (180, 60, 0))
        cart[n] = B(d, x + 18, 545, "Add to Cart", kind=((255, 216, 20), (20, 20, 20), (230, 190, 0)), w=249, h=36, radius=18)
    fx("dup-add-to-cart", c, img, cart["Wireless Mouse"], "Add to Cart", "Add the Wireless Mouse to the cart.", "Chrome")

    img, d, _ = scene("Extensions — zap", (100, 60, 1340, 860), menus=CODE, tb=36)
    d.rectangle(pt(101, 97, 148, 858), fill=(44, 44, 44))
    icons(d, ["doc", "magnifier", "share", "grid"], 124, 125, 10, 48, (200, 200, 200), (44, 44, 44))
    d.rectangle(pt(149, 97, 530, 858), fill=(243, 243, 243))
    T(d, 165, 110, "EXTENSIONS: MARKETPLACE", 11, (90, 90, 90))
    field(d, (165, 135, 515, 160), "Search Extensions in Marketplace", c=(150, 150, 150))
    inst = {}
    for i, (n, pub, desc) in enumerate([("Python", "Microsoft", "IntelliSense, linting, debugging"),
                                        ("Prettier - Code formatter", "Prettier", "Code formatter using prettier"),
                                        ("GitLens", "GitKraken", "Supercharge Git inside the editor"),
                                        ("ESLint", "Microsoft", "Integrates ESLint into the editor"),
                                        ("Docker", "Microsoft", "Create and manage containers"),
                                        ("Live Server", "Ritwick Dey", "Launch a local development server")]):
        y = 175 + i * 76
        d.rounded_rectangle(pt(165, y + 8, 205, y + 48), radius=6 * S, fill=(120 + i * 20, 150, 200 - i * 15))
        T(d, 218, y + 6, n, 13)
        T(d, 218, y + 26, desc, 11, (100, 100, 100))
        T(d, 218, y + 46, pub, 11, (120, 120, 120))
        inst[n] = B(d, 448, y + 44, "Install", kind=((0, 95, 184), (255, 255, 255), (0, 95, 184)), h=20, size=11, radius=3)
    bars(d, 570, 140, 22, 700, (232, 232, 232), step=28, h=10)
    fx("dup-install", c, img, inst["ESLint"], "Install", "Install the ESLint extension.", "VS Code")

    img, d, _ = scene("Untitled", menus=("TextEdit", "File", "Edit", "Format", "View", "Window", "Help"))
    B(d, 1135, 83, "Share", h=26)
    B(d, 1225, 83, "Save", h=26)
    bars(d, 160, 150, 22, 1100, LIGHT["fill"], step=28, h=10)
    panel(d, (470, 300, 970, 540))
    for k, (lab, val) in enumerate([("Save As:", "Untitled.txt"), ("Tags:", ""), ("Where:", "Documents")]):
        T(d, 560 - tw(d, lab), 322 + k * 42, lab, 13)
        field(d, (570, 316 + k * 42, 940, 342 + k * 42), val)
    B(d, 760, 490, "Cancel")
    dsave = B(d, 860, 490, "Save", kind="primary", w=80)
    fx("dup-save-dialog", c, img, dsave, "Save", "Click the Save button in the dialog.", "TextEdit")


def modal_dialog():
    c = "modal-dialog"
    img, d, _ = scene("Library", menus=("Photos", "File", "Edit", "Image", "View", "Window", "Help"))
    x = 900
    for s in ("Import", "Delete", "Share"):
        B(d, x, 83, s, h=26)
        x += tw(d, s) + 42
    thumbs(d, 150, 140, 7, 4, 150, 160)
    panel(d, (520, 122, 920, 320))
    d.rounded_rectangle(pt(545, 145, 593, 193), radius=10 * S, fill=(255, 160, 60))
    T(d, 610, 148, "Delete 3 photos?", 15)
    T(d, 610, 175, "These photos will be deleted from all", 12, LIGHT["dim"])
    T(d, 610, 192, "your devices and moved to Recently Deleted.", 12, LIGHT["dim"])
    B(d, 720, 270, "Cancel")
    t = B(d, 810, 270, "Delete", kind="primary", w=86)
    fx("modal-delete-photos", c, img, t, "Delete", "Click Delete in the dialog to confirm.", "Photos")

    img, d, _ = scene("Notes.txt — Edited", menus=("TextEdit", "File", "Edit", "Format", "View", "Window", "Help"))
    B(d, 1225, 83, "Save", h=26)
    bars(d, 160, 150, 22, 1100, LIGHT["fill"], step=28, h=10)
    panel(d, (470, 122, 970, 330))
    d.rounded_rectangle(pt(492, 145, 540, 193), radius=10 * S, fill=(150, 150, 160))
    T(d, 560, 145, "Do you want to save the changes made to", 13)
    T(d, 560, 165, "the document “Notes.txt”?", 13)
    T(d, 560, 195, "Your changes will be lost if you don’t save them.", 11, LIGHT["dim"])
    B(d, 495, 280, "Don’t Save")
    B(d, 760, 280, "Cancel")
    t = B(d, 850, 280, "Save", kind="primary", w=90)
    fx("modal-save-changes", c, img, t, "Save", "Click Save in the dialog to keep your changes.", "TextEdit")

    img, d, br = browser(["Store finder"], "maps.example.com/stores", app="Safari")
    T(d, 130, 160, "Find a store near you", 26)
    T(d, 130, 205, "Share your location to see the closest stores and opening hours.", 14, LIGHT["dim"])
    B(d, 130, 245, "Allow", kind="web", h=36, w=110)
    thumbs(d, 130, 310, 1, 1, 1180, 520)
    img, d = dim(img, 0.3)
    panel(d, (540, 300, 900, 470))
    T(d, 565, 322, "“maps.example.com” would like to use", 13)
    T(d, 565, 342, "your current location.", 13)
    T(d, 565, 370, "Safari will remember this for one day.", 11, LIGHT["dim"])
    B(d, 680, 425, "Don’t Allow")
    t = B(d, 810, 425, "Allow", kind="primary", w=70)
    fx("modal-allow-location", c, img, t, "Allow", "Click Allow in the location permission dialog.", "Safari")

    img, d, _ = scene("Users & Groups", (300, 80, 1140, 800), menus=SETTINGS)
    d.rectangle(pt(301, 133, 520, 799), fill=LIGHT["side"])
    rows(d, 310, 145, ["General", "Appearance", "Users & Groups", "Passwords", "Lock Screen"], w=200, dot=(120, 140, 200), sel="Users & Groups")
    rows(d, 560, 160, ["Admin", "Guest User", "Family"], w=540, h=44, dot=(160, 160, 170))
    B(d, 960, 755, "Cancel")
    B(d, 1050, 755, "OK", kind="primary", w=70)
    panel(d, (560, 280, 880, 570))
    ic(d, "lock", 720 * S, 318 * S, 18 * S, (120, 120, 130), None)
    for k, s in enumerate(["System Settings is trying to unlock", "Users & Groups.", "Enter your password to allow this."]):
        T(d, 720 - tw(d, s, 12) / 2, 350 + k * 19, s, 12)
    field(d, (590, 420, 850, 444), "admin")
    field(d, (590, 452, 850, 476), "••••••••")
    t = B(d, 590, 520, "Cancel", w=124)
    B(d, 726, 520, "Unlock", kind="primary", w=124)
    fx("modal-cancel-unlock", c, img, t, "Cancel", "Click Cancel in the password dialog.", "System Settings")

    img, d, _ = scene("Calendar", menus=CAL)
    week(d, 121, 122, 1319, 839)
    panel(d, (1000, 300, 1300, 520))
    T(d, 1020, 320, "Weekly 1:1", 15)
    T(d, 1020, 345, "Thu 3 Dec · 14:00–14:30", 12, LIGHT["dim"])
    T(d, 1020, 365, "Repeats every week", 12, LIGHT["dim"])
    B(d, 1020, 470, "Delete")
    panel(d, (520, 122, 920, 420))
    T(d, 545, 145, "You’re deleting an event that repeats.", 14)
    T(d, 545, 172, "Do you want to delete this and all future", 12, LIGHT["dim"])
    T(d, 545, 189, "occurrences, or only this one?", 12, LIGHT["dim"])
    out = {s: B(d, 570, 240 + k * 40, s, w=300, kind="primary" if k == 1 else None)
           for k, s in enumerate(["Delete This Event Only", "Delete All Future Events", "Cancel"])}
    fx("modal-delete-future", c, img, out["Delete All Future Events"], "Delete All Future Events",
       "In the dialog, choose Delete All Future Events.", "Calendar")

    img, d, rb, _ = excel()
    panel(d, (520, 330, 920, 500))
    d.rounded_rectangle(pt(540, 350, 584, 394), radius=8 * S, fill=(16, 124, 65))
    T(d, 600, 352, "A file named “Budget.xlsx” already exists", 13)
    T(d, 600, 372, "in this location. Do you want to replace it?", 13)
    B(d, 720, 455, "Cancel")
    t = B(d, 810, 455, "Replace", kind="primary", w=90)
    fx("modal-replace", c, img, t, "Replace", "Click Replace in the alert to overwrite the file.", "Excel")


def popup_covering():
    c = "popup-covering"
    img, d, br = browser(["Daily News"], "news.example.com")
    T(d, 120, 150, "Daily News", 28)
    for i in range(12):
        T(d, 120, 210 + i * 50, f"Headline {i + 1}: council approves new cycle lanes", 16)
    img, d = dim(img, 0.4)
    panel(d, (470, 300, 970, 560))
    T(d, 500, 325, "We value your privacy", 18)
    T(d, 500, 360, "We and our partners use cookies to personalise content", 12, LIGHT["dim"])
    T(d, 500, 378, "and ads, and to analyse our traffic.", 12, LIGHT["dim"])
    B(d, 500, 500, "Customise", w=130, h=36)
    t = B(d, 640, 500, "Reject all", w=150, h=36)
    B(d, 800, 500, "Accept all", kind="web", w=150, h=36)
    fx("popup-cookie-reject", c, img, t, "Reject all", "Close the cookie popup by clicking Reject all.", "Chrome")

    img, d, br = browser(["Weeknight Recipes"], "recipes.example.com", app="Safari")
    T(d, 120, 150, "30-minute pasta", 28)
    thumbs(d, 120, 200, 3, 2, 380, 280, gap=20)
    img, d = dim(img, 0.45)
    panel(d, (500, 250, 940, 610), radius=16)
    d.rounded_rectangle(pt(500, 250, 940, 380), radius=16 * S, fill=(255, 196, 120))
    d.rectangle(pt(500, 360, 940, 380), fill=LIGHT["menu"])
    T(d, 530, 400, "Get our weekly recipes", 20)
    T(d, 530, 435, "Five easy dinners in your inbox every Sunday.", 13, LIGHT["dim"])
    field(d, (530, 475, 910, 511), "Email address", c=(150, 150, 150))
    B(d, 530, 530, "Subscribe", kind=((230, 110, 30), (255, 255, 255), (230, 110, 30)), w=380, h=40)
    ic(d, "xc", 914 * S, 276 * S, 11 * S, (255, 255, 255), (140, 90, 40))
    fx("popup-newsletter-close", c, img, pt(900, 262, 928, 290), "", "Close the newsletter popup.", "Safari", "icon",
       "close (×) button in the top-right corner of the newsletter popup")

    img, d, br = browser(["Tech Reviews"], "reviews.example.com/laptops")
    T(d, 120, 150, "Best laptops of the year", 28)
    bars(d, 120, 200, 20, 1100, LIGHT["fill"], step=30, h=10)
    img, d = dim(img, 0.5)
    d.rectangle(pt(300, 200, 1140, 780), fill=(20, 60, 120))
    T(d, 312, 208, "Advertisement", 10, (180, 200, 230))
    T(d, 400, 380, "SUMMER SALE", 60, (255, 220, 80))
    T(d, 400, 470, "Up to 70% off headphones this week only", 20, (230, 240, 255))
    B(d, 400, 560, "Shop now", kind=((255, 220, 80), (20, 20, 20), (255, 220, 80)), w=200, h=50, size=18)
    d.rounded_rectangle(pt(1046, 210, 1132, 234), radius=12 * S, fill=(0, 0, 0))
    T(d, 1056, 214, "Close ad", 11, (255, 255, 255))
    ic(d, "x", 1118 * S, 222 * S, 4 * S, (255, 255, 255), None)
    fx("popup-close-ad", c, img, pt(1046, 210, 1132, 234), "Close ad", "Close the ad.", "Chrome")

    img, d, _ = scene("New Message", menus=MAIL)
    t = B(d, 420, 83, "Send", kind="primary", h=26, w=70)
    for k, s in enumerate(("Attach", "Format", "Photos")):
        B(d, 1060 + k * 85, 83, s, h=26, w=76)
    for i, lab in enumerate(["To:", "Cc:", "Subject:"]):
        T(d, 150, 140 + i * 34, lab, 13, LIGHT["dim"])
        d.line(pt(150, 164 + i * 34, 1300, 164 + i * 34), fill=(225, 225, 225), width=S)
    T(d, 190, 140, "sam@example.com", 13)
    T(d, 215, 208, "Friday lunch", 13)
    bars(d, 150, 260, 8, 900, LIGHT["fill"], step=26, h=10)
    panel(d, (1050, 34, 1420, 108), radius=16)
    d.rounded_rectangle(pt(1064, 50, 1104, 90), radius=9 * S, fill=(255, 80, 70))
    T(d, 1116, 46, "Calendar", 13)
    T(d, 1116, 66, "Team sync starts in 5 minutes", 12, LIGHT["dim"])
    fx("popup-send-under-banner", c, img, t, "Send", "Click Send to send the email.", "Mail")

    img, d, _ = scene("Notes", menus=("Notes", "File", "Edit", "Format", "View", "Window", "Help"))
    d.rectangle(pt(121, 123, 360, 839), fill=LIGHT["side"])
    rows(d, 130, 140, ["All iCloud", "Notes", "Recipes", "Work", "Recently Deleted"], w=220, dot=(250, 200, 60), sel="Notes")
    bars(d, 400, 150, 20, 850, LIGHT["fill"], step=28, h=10)
    panel(d, (1030, 34, 1420, 124), radius=16)
    d.rounded_rectangle(pt(1044, 50, 1084, 90), radius=9 * S, fill=(255, 149, 0))
    T(d, 1096, 44, "Reminders", 13)
    T(d, 1096, 64, "Submit expense report", 12)
    T(d, 1096, 82, "Due today at 17:00", 11, LIGHT["dim"])
    d.line(pt(1320, 34, 1320, 124), fill=LIGHT["edge"], width=S)
    d.line(pt(1320, 79, 1420, 79), fill=LIGHT["edge"], width=S)
    T(d, 1370 - tw(d, "Close") / 2, 48, "Close", 13, LIGHT["accent"])
    T(d, 1370 - tw(d, "Snooze") / 2, 93, "Snooze", 13, LIGHT["accent"])
    fx("popup-notification-close", c, img, pt(1321, 35, 1419, 78), "Close", "Dismiss the reminder notification by clicking Close.", "Notes")

    img, d, br = browser(["Northwind – Shop"], "northwind.example.com", app="Safari")
    T(d, 120, 152, "Northwind", 22)
    for k, s in enumerate(("Shop", "Journal", "About")):
        T(d, 760 + k * 100, 158, s, 14)
    t = B(d, 1180, 150, "Sign in", kind="web", h=34, w=120)
    thumbs(d, 120, 220, 2, 1, 580, 380, gap=40)
    bars(d, 120, 640, 6, 1100, LIGHT["fill"], step=26, h=10)
    panel(d, (100, 690, 520, 850))
    T(d, 125, 710, "We use cookies to make this site work and to", 13)
    T(d, 125, 730, "understand how you use it.", 13)
    B(d, 125, 790, "Got it", kind="web", w=100, h=34)
    fx("popup-signin-not-covered", c, img, t, "Sign in", "Click Sign in at the top right of the page.", "Safari")

    img, d, _ = scene("Slack", (160, 60, 1300, 860), menus=SLACK)
    d.rectangle(pt(161, 113, 400, 858), fill=(63, 14, 64))
    rows(d, 170, 130, ["Threads", "Huddles", "# general", "# design"], w=220, h=28, c=(220, 205, 222))
    for i in range(9):
        d.rounded_rectangle(pt(430, 140 + i * 70, 466, 176 + i * 70), radius=6 * S, fill=(150 + i * 10, 120, 160))
        bars(d, 480, 142 + i * 70, 2, 700, LIGHT["fill"], step=18, h=9, seed=i)
    img, d = dim(img, 0.35)
    panel(d, (520, 330, 940, 520))
    T(d, 545, 352, "A new version of Slack is available", 16)
    T(d, 545, 382, "Restart to update now, or we’ll do it the next", 13, LIGHT["dim"])
    T(d, 545, 400, "time you quit.", 13, LIGHT["dim"])
    t = B(d, 700, 470, "Later", w=90)
    B(d, 800, 470, "Restart Now", kind="green", w=120)
    fx("popup-update-later", c, img, t, "Later", "Postpone the update by clicking Later.", "Slack")

    img, d, br = browser(["Your cart"], "shop.example.com/cart")
    T(d, 120, 150, "Your cart (2 items)", 24)
    for i, (n, p) in enumerate([("Wireless Mouse", "$24.99"), ("USB-C Hub", "$39.00")]):
        y = 210 + i * 130
        d.rounded_rectangle(pt(120, y, 220, y + 100), radius=8 * S, fill=(235, 238, 244))
        T(d, 240, y + 20, n, 15)
        T(d, 240, y + 46, p, 14, (180, 60, 0))
    d.rounded_rectangle(pt(900, 200, 1320, 520), radius=12 * S, fill=(248, 248, 248), outline=(225, 225, 225), width=S)
    T(d, 925, 222, "Order summary", 17)
    for k, (a, b) in enumerate([("Subtotal", "$63.99"), ("Shipping", "Free"), ("Total", "$63.99")]):
        T(d, 925, 265 + k * 32, a, 14)
        T(d, 1290 - tw(d, b, 14), 265 + k * 32, b, 14)
    t = B(d, 925, 400, "Proceed to checkout", kind=((255, 216, 20), (20, 20, 20), (230, 190, 0)), w=370, h=40, radius=20)
    panel(d, (1050, 540, 1340, 850), radius=14)
    d.rounded_rectangle(pt(1050, 540, 1340, 600), radius=14 * S, fill=(26, 115, 232))
    d.rectangle(pt(1050, 585, 1340, 600), fill=LIGHT["menu"])
    T(d, 1070, 557, "Chat with us", 15, (255, 255, 255))
    ic(d, "minus", 1316 * S, 568 * S, 6 * S, (255, 255, 255), None)
    T(d, 1070, 620, "Hi! Need help with your order?", 13)
    B(d, 1070, 790, "Start chat", kind="web", w=250, h=36)
    fx("popup-checkout-beside-chat", c, img, t, "Proceed to checkout", "Click Proceed to checkout.", "Chrome")


def tiny_icons():
    c = "tiny-icons"
    L = LIGHT

    def file_rows(d, x, y, n, w):
        for i in range(n):
            ic(d, "doc", (x + 10) * S, (y + 11 + i * 26) * S, 8 * S, (140, 160, 200), None)
            bars(d, x + 28, y + 7 + i * 26, 1, w, L["fill"], h=8, seed=i)

    img, d, _ = scene("Downloads", (200, 100, 1240, 780))
    b = icons(d, ["list", "grid", "sort", "share", "gear", "trash", "magnifier"], 1060, 126, 6, 26, L["icon"], L["chrome"])
    file_rows(d, 230, 175, 20, 600)
    fx("tiny-gear", c, img, b["gear"], "", "Click the settings gear icon.", "Finder", "icon", "small settings (gear) icon in the top-right of the window toolbar")

    img, d, _ = scene("Inbox", menus=MAIL)
    b = icons(d, ["compose", "folder", "trash", "reply", "flag", "magnifier"], 320, 96, 7, 30, L["icon"], L["chrome"])
    file_rows(d, 150, 150, 24, 900)
    fx("tiny-trash", c, img, b["trash"], "", "Delete this message with the trash icon.", "Mail", "icon", "small trash can (delete) icon in the Mail toolbar")

    img, d, _ = scene("Library", (60, 40, 1380, 880), menus=("Photos", "File", "Edit", "Image", "View", "Window", "Help"))
    b = icons(d, ["info", "heart", "share", "refresh", "trash"], 1220, 66, 7.5, 32, L["icon"], L["chrome"])
    thumbs(d, 90, 110, 8, 5, 145, 140)
    fx("tiny-share", c, img, b["share"], "", "Click the share icon.", "Photos", "icon", "small share icon (square with an arrow pointing up) in the toolbar")

    img, d, rb, _ = excel()
    b = icons(d, ["sort", "filter", "magnifier", "plus", "gear", "info"], 1268, 84, 6, 22, L["icon"], L["chrome"], hit=20)
    fx("tiny-filter", c, img, b["filter"], "", "Turn on the filter with the funnel icon.", "Excel", "icon", "small filter (funnel) icon at the top right, next to the sort icon")

    img, d, _ = scene("Notes", menus=("Notes", "File", "Edit", "Format", "View", "Window", "Help"))
    d.rectangle(pt(121, 123, 360, 839), fill=L["side"])
    rows(d, 130, 140, ["All iCloud", "Notes", "Recipes", "Work"], w=220, dot=(250, 200, 60), sel="Notes")
    d.line(pt(121, 810, 360, 810), fill=L["edge"], width=S)
    b = icons(d, ["list", "grid", "filter", "sort"], 140, 825, 6.5, 26, L["icon"], L["side"])
    bars(d, 400, 150, 22, 850, L["fill"], step=28, h=10)
    fx("tiny-sort", c, img, b["sort"], "", "Change the sort order with the sort icon.", "Notes", "icon",
       "small sort icon (up and down arrows) at the bottom-left of the sidebar")

    img, d, _ = scene("Slack", (160, 60, 1300, 860), menus=SLACK)
    d.rectangle(pt(161, 72, 1299, 112), fill=(52, 10, 54))
    window_lights = [(255, 95, 87), (254, 188, 46), (40, 200, 64)]
    for i, col in enumerate(window_lights):
        d.ellipse(pt(176 + i * 20, 74, 188 + i * 20, 86), fill=col)
    field(d, (560, 80, 900, 104), "Search Acme", c=(150, 150, 150))
    b = icons(d, ["magnifier", "info", "bell", "person"], 1180, 92, 7, 30, (230, 215, 235), (52, 10, 54))
    d.rectangle(pt(161, 113, 400, 858), fill=(63, 14, 64))
    rows(d, 170, 130, ["Threads", "Huddles", "# general", "# design"], w=220, h=28, c=(220, 205, 222))
    for i in range(9):
        bars(d, 480, 142 + i * 70, 2, 700, L["fill"], step=18, h=9, seed=i)
    fx("tiny-bell", c, img, b["bell"], "", "Open notifications with the bell icon.", "Slack", "icon", "small notifications (bell) icon in the top bar, top-right")

    img, d, _ = scene("Users & Groups", (300, 80, 1140, 800), menus=SETTINGS)
    d.rectangle(pt(301, 133, 520, 799), fill=L["side"])
    rows(d, 310, 145, ["General", "Appearance", "Users & Groups", "Passwords"], w=200, dot=(120, 140, 200), sel="Users & Groups")
    d.rounded_rectangle(pt(560, 160, 1100, 400), radius=8 * S, fill=(255, 255, 255), outline=(215, 215, 215), width=S)
    rows(d, 570, 170, ["Admin", "Guest User", "Family"], w=520, h=44, dot=(160, 160, 170))
    d.line(pt(560, 376, 1100, 376), fill=(215, 215, 215), width=S)
    b = icons(d, ["plus", "minus"], 572, 388, 5.5, 22, L["icon"], (255, 255, 255), hit=20)
    d.line(pt(583, 377, 583, 399), fill=(215, 215, 215), width=S)
    d.line(pt(605, 377, 605, 399), fill=(215, 215, 215), width=S)
    fx("tiny-plus", c, img, b["plus"], "", "Add a user with the + button.", "System Settings", "icon", "small plus (+) button below the users list, bottom-left")

    img, d, _ = scene("Calendar", menus=CAL)
    b = icons(d, ["chevl", "chevr", "plus", "info", "magnifier"], 1180, 96, 7, 28, L["icon"], L["chrome"])
    week(d, 121, 122, 1319, 839)
    fx("tiny-info", c, img, b["info"], "", "Show event details with the info icon.", "Calendar", "icon", "small info icon (letter i in a circle) in the toolbar")


def similar_icons():
    c = "similar-icons"
    L = LIGHT
    cases = [("archive", "Mail", MAIL, ["compose", "archive", "trash", "reply", "forward", "flag"], "Archive this message.",
              "archive icon (box with a lid and a slot), directly left of the trash can"),
             ("bookmark", "Books", ("Books", "File", "Edit", "View", "Window", "Help"), ["list", "star", "bookmark", "magnifier", "share"],
              "Bookmark this page with the bookmark icon.", "bookmark icon (ribbon with a notch at the bottom), right of the star"),
             ("alarm", "Clock", ("Clock", "File", "Edit", "View", "Window", "Help"), ["bell", "alarm", "plus", "info"],
              "Add an alarm with the alarm clock icon.", "alarm clock icon (clock face with two bells on top), right of the bell"),
             ("upload", "Finder", None, ["share", "upload", "download", "trash"], "Upload a file with the upload icon.",
              "upload icon (arrow pointing up out of a tray), between the share and download icons"),
             ("forward", "Mail", MAIL, ["reply", "forward", "trash", "archive", "flag"], "Forward this email.",
              "forward icon (arrow pointing right), next to the reply arrow"),
             ("heart", "Photos", ("Photos", "File", "Edit", "Image", "View", "Window", "Help"), ["info", "star", "heart", "share", "trash"],
              "Mark this photo as a favourite with the heart icon.", "favourite (heart) icon, between the star and the share icon")]
    for k, (target, app, menus, names, ins, desc) in enumerate(cases):
        rect = [(120, 70, 1320, 840), (200, 90, 1240, 820), (360, 140, 1080, 700), (60, 40, 1380, 880), (220, 60, 1300, 860), (90, 50, 1350, 870)][k]
        img, d, _ = scene(app if k != 3 else "Shared Drive", rect, menus=menus or ("Finder", "File", "Edit", "View", "Go", "Window", "Help"))
        x0, y0, x1, y1 = rect
        start = x0 + 260 if k % 2 == 0 else x1 - 40 * len(names) - 10
        b = icons(d, names, start, y0 + 26, 10, 40, L["icon"], L["chrome"])
        if app == "Photos":
            thumbs(d, x0 + 40, y0 + 80, 1, 1, x1 - x0 - 80, y1 - y0 - 120)
        else:
            bars(d, x0 + 40, y0 + 90, int((y1 - y0 - 120) / 28), x1 - x0 - 100, L["fill"], step=28, h=10, seed=k)
        fx(f"similar-{target}", c, img, b[target], "", ins, app, "icon", desc)


def dark_mode():
    c = "dark-mode"
    Dk = DARK
    grey = (118, 118, 118)
    img, d, _ = scene("Downloads", th=Dk)
    d.rectangle(pt(121, 123, 330, 839), fill=Dk["side"])
    T(d, 135, 135, "Favourites", 11, (90, 90, 90))
    r = rows(d, 125, 155, ["AirDrop", "Recents", "Applications", "Desktop", "Documents", "Downloads", "iCloud Drive"], Dk, w=200,
             c=grey, dot=(70, 100, 150))
    for i in range(18):
        ic(d, "doc", 370 * S, (151 + i * 34) * S, 9 * S, (90, 100, 120), None)
        bars(d, 390, 146 + i * 34, 1, 600, Dk["fill"], h=9, seed=i)
    fx("dark-finder-downloads", c, img, r["Downloads"], "Downloads", "Click Downloads in the sidebar.", "Finder")

    img, d, _ = scene("main.py — zap", (60, 40, 1380, 880), Dk, menus=CODE, tb=36)
    d.rectangle(pt(61, 77, 108, 856), fill=(44, 44, 44))
    icons(d, ["doc", "magnifier", "share", "grid"], 84, 105, 10, 48, (110, 110, 110), (44, 44, 44))
    d.rectangle(pt(109, 77, 380, 856), fill=(37, 37, 38))
    rows(d, 115, 90, ["src", "main.py", "eval.py", "tests", "README.md", "pyproject.toml"], Dk, w=250, h=24, size=12, c=(160, 160, 160))
    for i in range(26):
        x = 420 + (i % 4) * 24
        T(d, 395, 92 + i * 27, f"{i + 1:>3}", 11, (90, 90, 90), MONO)
        d.rounded_rectangle(pt(x, 96 + i * 27, x + 120 + (i * 53) % 420, 104 + i * 27), radius=4 * S,
                            fill=[(86, 156, 214), (206, 145, 120), (78, 201, 176), (156, 220, 254)][i % 4])
    d.rectangle(pt(61, 856, 1379, 879), fill=(24, 24, 24))
    sb, x = {}, 1370
    for s in reversed(["Ln 42, Col 7", "Spaces: 4", "UTF-8", "LF", "Python"]):
        x -= tw(d, s, 11) + 18
        T(d, x + 9, 861, s, 11, grey)
        sb[s] = pt(x, 857, x + tw(d, s, 11) + 18, 879)
    T(d, 75, 861, "main", 11, grey)
    fx("dark-vscode-encoding", c, img, sb["UTF-8"], "UTF-8", "Click UTF-8 in the status bar to change the file encoding.", "VS Code")

    img, d, _ = scene("python3 — 80×24", (200, 120, 1100, 760), Dk, menus=("Terminal", "Shell", "Edit", "View", "Window", "Help"), tb=28)
    tabs = {}
    for k, s in enumerate(["zsh", "node server.js", "python3"]):
        box = (201 + k * 300, 149, 201 + (k + 1) * 300 - 1, 175)
        d.rectangle(pt(*box), fill=(52, 52, 54) if k == 1 else (36, 36, 38))
        T(d, box[0] + 150 - tw(d, s, 12) / 2, 154, s, 12, (210, 210, 210) if k == 1 else grey)
        tabs[s] = pt(*box)
    for i, s in enumerate(["$ npm run dev", "> zap@0.1.0 dev", "> node server.js", "", "Listening on http://localhost:3000",
                           "GET / 200 4ms", "GET /api/plan 200 812ms"]):
        T(d, 215, 190 + i * 22, s, 12, (190, 190, 190), MONO)
    fx("dark-terminal-tab", c, img, tabs["python3"], "python3", "Switch to the python3 tab.", "Terminal")

    img, d, _ = scene("Battery", (300, 80, 1140, 800), Dk, menus=SETTINGS)
    d.rectangle(pt(301, 133, 540, 799), fill=Dk["side"])
    field(d, (312, 142, 528, 166), "Search", Dk, c=(100, 100, 100))
    r = rows(d, 310, 178, ["Wi-Fi", "Bluetooth", "Network", "Notifications", "Sound", "Focus", "General", "Appearance", "Displays",
                           "Wallpaper", "Battery", "Lock Screen", "Users & Groups"], Dk, w=220, h=28, c=grey, dot=(70, 90, 130))
    T(d, 580, 150, "Battery", 18, Dk["fg"])
    for i, s in enumerate(["Low Power Mode", "Battery Health", "Options…"]):
        d.rounded_rectangle(pt(580, 190 + i * 52, 1110, 234 + i * 52), radius=8 * S, fill=(40, 40, 42))
        T(d, 596, 203 + i * 52, s, 13, (170, 170, 170))
    fx("dark-settings-battery", c, img, r["Battery"], "Battery", "Open Battery in the sidebar.", "System Settings")

    img, d, _ = scene("Notes", th=Dk, menus=("Notes", "File", "Edit", "Format", "View", "Window", "Help"))
    d.rectangle(pt(121, 123, 360, 839), fill=Dk["side"])
    rows(d, 130, 140, ["All iCloud", "Notes", "Recipes", "Work"], Dk, w=220, dot=(200, 160, 40), c=(150, 150, 150), sel="Notes")
    ic(d, "plus", 142 * S, 816 * S, 6 * S, (105, 105, 105), None)
    T(d, 156, 807, "New Folder", 13, (105, 105, 105))
    bars(d, 400, 150, 20, 850, Dk["fill"], step=28, h=10)
    fx("dark-notes-new-folder", c, img, pt(130, 802, 156 + tw(d, "New Folder") + 6, 830), "New Folder", "Click New Folder at the bottom of the sidebar.", "Notes")

    img, d, _ = scene("Slack", (160, 60, 1300, 860), Dk, menus=SLACK)
    d.rectangle(pt(161, 113, 400, 858), fill=(25, 25, 27))
    r = rows(d, 170, 130, ["Threads", "Huddles", "Drafts & sent", "Directories"], Dk, w=220, h=28, c=(128, 128, 128))
    T(d, 180, 260, "Channels", 12, (95, 95, 95))
    rows(d, 170, 280, ["# general", "# design", "# random", "# engineering"], Dk, w=220, h=28, c=(128, 128, 128))
    for i in range(9):
        bars(d, 480, 142 + i * 70, 2, 700, Dk["fill"], step=18, h=9, seed=i)
    fx("dark-slack-drafts", c, img, r["Drafts & sent"], "Drafts & sent", "Open Drafts & sent.", "Slack")

    img, d, _ = scene("Calendar", th=Dk, menus=CAL)
    seg = ["Day", "Week", "Month", "Year"]
    for k, s in enumerate(seg):
        B(d, 600 + k * 70, 84, s, Dk, kind=((52, 52, 54) if s == "Week" else (40, 40, 42), (150, 150, 150), (64, 64, 66)), w=70, h=24, size=12, radius=4)
    t = B(d, 1180, 84, "Today", Dk, kind=(Dk["chrome"], (128, 128, 128), (66, 66, 68)), w=60, h=24, size=12)
    icons(d, ["chevl", "chevr"], 1260, 96, 6, 26, (110, 110, 110), Dk["chrome"])
    week(d, 121, 122, 1319, 839, Dk)
    fx("dark-calendar-today", c, img, t, "Today", "Jump back to today with the Today button.", "Calendar")

    img, d, _ = scene("Inbox", th=Dk, menus=MAIL)
    b = icons(d, ["compose", "archive", "trash", "reply", "forward", "flag", "magnifier"], 700, 96, 9, 38, (108, 108, 108), Dk["chrome"])
    for i in range(10):
        bars(d, 150, 150 + i * 64, 2, 1000, Dk["fill"], step=20, h=9, seed=i)
    fx("dark-mail-flag", c, img, b["flag"], "", "Flag this message.", "Mail", "icon", "flag icon in the dark toolbar, second from the right")


SETTINGS_ALL = ["Wi-Fi", "Bluetooth", "Network", "VPN", "Notifications", "Sound", "Focus", "Screen Time", "General", "Appearance",
                "Accessibility", "Control Centre", "Siri & Spotlight", "Privacy & Security", "Desktop & Dock", "Displays", "Wallpaper",
                "Screen Saver", "Battery", "Lock Screen", "Touch ID & Password", "Users & Groups", "Passwords", "Internet Accounts",
                "Game Center", "iCloud", "Wallet & Apple Pay", "Keyboard", "Mouse", "Trackpad", "Game Controllers", "Printers & Scanners",
                "Time Machine", "Date & Time", "Sharing", "Startup Disk", "Software Update", "Storage"]


def settings_long(items=SETTINGS_ALL):
    img, d, _ = scene("System Settings", (300, 40, 1140, 885), menus=SETTINGS)
    d.rectangle(pt(301, 93, 540, 884), fill=LIGHT["side"])
    r = rows(d, 308, 106, items, w=225, h=20.2, size=12, dot=(120, 140, 200))
    T(d, 580, 110, "General", 18)
    for i in range(8):
        d.rounded_rectangle(pt(580, 150 + i * 50, 1110, 190 + i * 50), radius=8 * S, fill=(246, 246, 246))
    return img, r


def dense_ui():
    c = "dense-ui"
    img, d, rb, _ = excel()
    fx("dense-ribbon-wrap-text", c, img, rb["Wrap Text"], "Wrap Text", "Click Wrap Text in the ribbon.", "Excel")

    img, r = settings_long()
    fx("dense-settings-printers", c, img, r["Printers & Scanners"], "Printers & Scanners", "Open Printers & Scanners.", "System Settings")

    img, d, _ = scene("Documents", (120, 50, 1320, 885))
    names = sorted([f"report-2024-{m:02d}.pdf" for m in range(1, 13)] + [f"report-2024-{m:02d}-draft.pdf" for m in (3, 7, 11)] +
                   [f"invoice-{n:03d}.pdf" for n in range(101, 112)] + [f"notes-{w}.txt" for w in ("mon", "tue", "wed", "thu", "fri")] +
                   ["budget.xlsx", "budget-old.xlsx", "slides.key", "photo-001.jpg", "photo-002.jpg", "readme.md", "todo.txt"])
    for k, h in enumerate(("Name", "Date Modified", "Size", "Kind")):
        T(d, [150, 700, 950, 1100][k], 110, h, 11, LIGHT["dim"])
    fr = {}
    for i, n in enumerate(names):
        y = 128 + i * 18.4
        if i % 2:
            d.rectangle(pt(121, y, 1319, y + 18.4), fill=(245, 246, 248))
        ic(d, "doc", 140 * S, (y + 9) * S, 7 * S, (140, 160, 200), None)
        T(d, 152, y + 3, n, 11)
        T(d, 700, y + 3, f"{1 + i % 28} Nov 2024 at {9 + i % 9}:{(i * 7) % 60:02d}", 11, LIGHT["dim"])
        T(d, 950, y + 3, f"{(i * 37) % 900 + 12} KB", 11, LIGHT["dim"])
        T(d, 1100, y + 3, "PDF document" if n.endswith(".pdf") else "Document", 11, LIGHT["dim"])
        fr[n] = pt(121, y, 1319, y + 18.4)
    assert y < 870, y
    fx("dense-finder-similar-names", c, img, fr["report-2024-11.pdf"], "report-2024-11.pdf", "Open report-2024-11.pdf.", "Finder")

    img, d, _ = scene("zap — Explorer", (100, 50, 1340, 885), menus=CODE, tb=36)
    d.rectangle(pt(101, 87, 440, 884), fill=(243, 243, 243))
    tree = [("src", 0), ("app", 1), ("main.swift", 2), ("AppDelegate.swift", 2), ("views", 1), ("Overlay.swift", 2), ("Pointer.swift", 2),
            ("Sidebar.swift", 2), ("model", 1), ("Plan.swift", 2), ("Step.swift", 2), ("Guide.swift", 2), ("platform", 1),
            ("Capture.swift", 2), ("Accessibility.swift", 2), ("EvalHarvest.swift", 2), ("tests", 0), ("PlanTests.swift", 1),
            ("GuideTests.swift", 1), ("EvalTests.swift", 1), ("scripts", 0), ("build.sh", 1), ("sign.sh", 1), ("release.sh", 1),
            (".gitignore", 0), (".editorconfig", 0), ("Package.swift", 0), ("Package.resolved", 0), ("package.json", 0),
            ("package-lock.json", 0), ("tsconfig.base.json", 0), ("tsconfig.build.json", 0), ("tsconfig.json", 0), ("tsconfig.test.json", 0),
            ("vite.config.ts", 0), ("README.md", 0), ("LICENSE", 0), ("CHANGELOG.md", 0)]
    tb = {}
    for i, (n, lvl) in enumerate(tree):
        y = 96 + i * 20.5
        T(d, 120 + lvl * 16, y + 3, n, 12, (40, 40, 40))
        tb[n] = pt(102, y, 439, y + 20.5)
    bars(d, 480, 120, 26, 760, (232, 232, 232), step=28, h=10)
    fx("dense-explorer-tsconfig", c, img, tb["tsconfig.json"], "tsconfig.json", "Open tsconfig.json in the file explorer.", "VS Code")

    img, d, _ = scene("Slack", (160, 40, 1300, 885), menus=SLACK)
    d.rectangle(pt(161, 93, 420, 884), fill=(63, 14, 64))
    chans = ["general", "random", "announcements", "design", "design-crit", "eng", "eng-infra", "eng-mobile", "eng-web", "help-desk",
             "hiring", "incidents", "launch", "marketing", "ops", "proj-atlas", "proj-beacon", "proj-zap", "proj-zap-design",
             "proj-zap-eval", "proj-zap-evals-archive", "proj-zap-infra", "qa", "release", "sales", "security", "social", "standup",
             "support", "team-berlin", "team-london", "team-nyc", "watercooler", "wins", "zzz-archive"]
    r = rows(d, 168, 100, ["# " + ch for ch in chans], w=245, h=22, size=12, c=(220, 205, 222))
    for i in range(10):
        bars(d, 460, 120 + i * 70, 2, 700, LIGHT["fill"], step=18, h=9, seed=i)
    fx("dense-slack-channel", c, img, r["# proj-zap-eval"], "# proj-zap-eval", "Open the #proj-zap-eval channel.", "Slack")

    img, d, _ = scene("Calendar", (60, 40, 1380, 880), menus=CAL)
    cw, ch = (1318 / 7), (790 / 5)
    evs = ["Standup", "Design review", "1:1 Alex", "Gym", "Lunch", "Planning", "Retro", "Dinner", "Yoga", "Demo", "Dentist", "Call Mum",
           "Flight", "Haircut", "Book club", "Interview"]
    chip = {}
    for k, dn in enumerate(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]):
        T(d, 66 + k * cw, 80, dn, 12, LIGHT["dim"])
    for wk in range(5):
        for dy in range(7):
            x, y, day = 61 + dy * cw, 96 + wk * ch, wk * 7 + dy + 1
            d.rectangle(pt(x, y, x + cw, y + ch), outline=(228, 228, 228), width=1)
            if day > 31:
                continue
            T(d, x + cw - 24, y + 4, str(day), 12, LIGHT["dim"])
            for e in range((day * 5) % 4):
                name = "Dentist" if (day, e) == (19, 1) else evs[(day * 3 + e * 5) % len(evs)].replace("Dentist", "Dinner")
                box = pt(x + 4, y + 24 + e * 22, x + cw - 4, y + 44 + e * 22)
                d.rounded_rectangle(box, radius=4 * S, fill=[(204, 226, 255), (255, 222, 200), (214, 240, 214)][(day + e) % 3])
                T(d, x + 10, y + 27 + e * 22, name, 11)
                chip[(day, name)] = box
    fx("dense-calendar-dentist", c, img, chip[(19, "Dentist")], "Dentist", "Open the Dentist appointment.", "Calendar")

    img, d, _ = scene("Keyboard Shortcuts", (300, 40, 1140, 885), menus=SETTINGS)
    items = ["Turn Dock hiding on/off", "Show Launchpad", "Show Notification Centre", "Turn Do Not Disturb on/off", "Show Desktop",
             "Mission Control", "Application windows", "Move left a space", "Move right a space", "Switch to Desktop 1", "Switch to Desktop 2",
             "Switch to Desktop 3", "Change the way Tab moves focus", "Turn keyboard access on/off", "Move focus to the menu bar",
             "Move focus to the Dock", "Move focus to active window", "Move focus to window toolbar", "Move focus to floating window",
             "Move focus to next window", "Move focus to status menus", "Save picture of screen as a file", "Copy picture of screen",
             "Save picture of selected area", "Copy picture of selected area", "Screenshot and recording options", "Show Spotlight search",
             "Show Finder search window", "Select the previous input source", "Select next source in Input menu", "Zoom in", "Zoom out",
             "Turn zoom on or off", "Invert colours", "Show Help menu"]
    cb = {}
    for i, s in enumerate(items):
        y = 100 + i * 22.5
        on = i % 3 != 2
        d.rounded_rectangle(pt(330, y + 4, 344, y + 18), radius=3 * S, fill=LIGHT["accent"] if on else (255, 255, 255),
                            outline=LIGHT["accent"] if on else (170, 170, 170), width=S)
        if on:
            d.line(pt(333, y + 11, 336.5, y + 14.5, 341, y + 7.5), fill=(255, 255, 255), width=2 * S)
        T(d, 356, y + 3, s, 12)
        T(d, 1000, y + 3, ["⌥⌘D", "F4", "", "", "F11", "⌃↑", "⌃↓", "⌃←", "⌃→"][i % 9], 12, LIGHT["dim"])
        cb[s] = pt(327, y + 1, 347, y + 21)
    assert "Show Notification Centre" in items and items.index("Show Notification Centre") % 3 == 2
    fx("dense-shortcut-checkbox", c, img, cb["Show Notification Centre"], "", "Turn on the Show Notification Centre shortcut.", "System Settings",
       "icon", "unchecked checkbox to the left of Show Notification Centre")

    vals = {(0, r): s for r, s in enumerate(["Rent", "Utilities", "Internet", "Groceries", "Transport", "Insurance", "Phone", "Gym",
                                             "Streaming", "Eating out", "Gifts", "Travel", "Subtotal", "Tax", "Total", "Savings"], start=2)}
    vals.update({(c2, r): f"{(r * 131 + c2 * 71) % 900 + 40}.00" for c2 in range(1, 13) for r in range(2, 18)})
    vals.update({(c2, 1): m for c2, m in enumerate(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"], start=1)})
    img, d, rb, cl = excel(vals=vals)
    fx("dense-cell-total", c, img, cl["Total"], "Total", "Click the cell that says Total.", "Excel")


def web_page():
    c = "web-page"
    img, d, br = browser(["Brightly – Docs your team reads", "Inbox (3)"], "brightly.example.com")
    T(d, 120, 152, "Brightly", 20)
    for k, s in enumerate(("Product", "Pricing", "Docs")):
        T(d, 720 + k * 100, 156, s, 14)
    link(d, 1050, 156, "Log in", 14, (40, 40, 40), underline=False)
    link(d, 1140, 156, "Sign up", 14, (26, 115, 232))
    T(d, 330, 330, "Docs your team will actually read", 40)
    T(d, 420, 400, "Write once, keep it current, and find anything in seconds.", 16, LIGHT["dim"])
    t = B(d, 520, 470, "Sign up", kind="web", w=180, h=50, size=17, radius=10)
    B(d, 720, 470, "Book a demo", w=180, h=50, size=17, radius=10)
    fx("web-signup-hero", c, img, t, "Sign up", "Click the large Sign up button in the middle of the page.", "Chrome")

    img, d, br = browser(["World news"], "news.example.com/world", app="Safari")
    T(d, 120, 160, "World", 30)
    thumbs(d, 120, 220, 3, 1, 380, 230, gap=20)
    bars(d, 120, 480, 12, 1150, LIGHT["fill"], step=28, h=10)
    fx("web-address-bar", c, img, br["url"], "news.example.com/world", "Click the address bar.", "Safari")

    img, d, br = browser(["Inbox (3)", "Docs – Q3 plan", "Weather"], "mail.example.com/inbox")
    bars(d, 120, 160, 22, 1150, LIGHT["fill"], step=30, h=10)
    fx("web-new-tab-plus", c, img, br["plus"], "", "Open a new tab.", "Chrome", "icon", "new tab (+) button to the right of the last tab")

    img, d, br = browser(["ClipKeeper – Download"], "clipkeeper.example.com/download", app="Safari")
    d.rectangle(pt(81, 136, 1359, 180), fill=(30, 30, 40))
    T(d, 110, 148, "ClipKeeper", 16, (255, 255, 255))
    T(d, 120, 220, "Download ClipKeeper for Mac", 28)
    T(d, 120, 265, "A tiny clipboard manager that remembers everything you copy.", 14, LIGHT["dim"])
    t = B(d, 120, 310, "Download", kind="web", w=200, h=48, size=17, radius=10)
    T(d, 120, 370, "Version 2.4.1 · 48 MB · macOS 13 or later", 12, LIGHT["dim"])
    bars(d, 120, 420, 12, 700, LIGHT["fill"], step=28, h=10)
    d.rectangle(pt(960, 210, 1320, 640), fill=(240, 250, 240), outline=(200, 220, 200), width=S)
    T(d, 970, 216, "Advertisement", 10, LIGHT["dim"])
    T(d, 990, 300, "Your Mac is slow!", 22, (160, 30, 30))
    T(d, 990, 340, "Speed it up in one click.", 14)
    B(d, 990, 420, "Download", kind=((40, 170, 60), (255, 255, 255), (40, 170, 60)), w=300, h=60, size=20, radius=8)
    fx("web-download-not-ad", c, img, t, "Download", "Click the real Download button for ClipKeeper, not the one in the ad.", "Safari")

    img, d, br = browser(["pillow draw rounded rectangle – Search"], "search.example.com/?q=pillow+draw+rounded+rectangle")
    field(d, (120, 150, 820, 186), "pillow draw rounded rectangle")
    results = [("Sponsored", "ImageKit – Fast image API for developers", "imagekit.example.com"),
               ("", "ImageDraw module - Pillow (PIL Fork) documentation", "pillow.example.org › reference › ImageDraw"),
               ("", "How to draw a rounded rectangle with PIL - Q&A", "qa.example.com › questions › 7787375"),
               ("", "Drawing shapes with Pillow – a practical tutorial", "tutorials.example.com › pillow-shapes"),
               ("", "Pillow 10 release notes", "pillow.example.org › releasenotes")]
    lk = {}
    for i, (sp, title, src) in enumerate(results):
        y = 220 + i * 110
        if sp:
            T(d, 120, y - 18, sp, 11)
        T(d, 120, y, src, 12, (60, 64, 67))
        lk[title] = link(d, 120, y + 22, title, 18, (26, 13, 171), underline=False)
        bars(d, 120, y + 56, 2, 640, LIGHT["fill"], step=18, h=8, seed=i)
    fx("web-search-result", c, img, lk["ImageDraw module - Pillow (PIL Fork) documentation"], "ImageDraw module - Pillow (PIL Fork) documentation",
       "Open the Pillow documentation result.", "Chrome")

    img, d, br = browser(["The Long Read"], "blog.example.com/posts/slow-software")
    d.rectangle(pt(81, 136, 1359, 186), fill=(20, 20, 20))
    T(d, 110, 150, "The Long Read", 17, (255, 255, 255))
    B(d, 1210, 145, "Subscribe", kind=((255, 255, 255), (20, 20, 20), (255, 255, 255)), w=120, h=32)
    bars(d, 300, 220, 10, 840, LIGHT["fill"], step=28, h=10)
    pre = "Want more essays like this one? "
    T(d, 300, 510, pre, 16)
    t = link(d, 300 + tw(d, pre, 16), 510, "Subscribe", 16, (26, 13, 171))
    T(d, 300 + tw(d, pre + "Subscribe", 16), 510, " and get one post a week.", 16)
    bars(d, 300, 560, 9, 840, LIGHT["fill"], step=28, h=10, seed=3)
    fx("web-inline-link-vs-header", c, img, t, "Subscribe", "Click the Subscribe link in the article text, not the header button.", "Chrome")

    img, d, br = browser(["Sign in – Acme"], "accounts.example.com/login", app="Safari")
    d.rounded_rectangle(pt(520, 200, 920, 640), radius=14 * S, fill=(255, 255, 255), outline=(220, 220, 220), width=S)
    T(d, 560, 230, "Log in to Acme", 22)
    T(d, 560, 290, "Email", 13)
    field(d, (560, 312, 880, 348), "name@example.com", c=(150, 150, 150))
    T(d, 560, 370, "Password", 13)
    field(d, (560, 392, 880, 428))
    t = link(d, 880 - tw(d, "Forgot password?"), 440, "Forgot password?", 13, (26, 115, 232), underline=False)
    B(d, 560, 480, "Log in", kind="web", w=320, h=40)
    T(d, 590, 560, "Don’t have an account?", 13, LIGHT["dim"])
    link(d, 590 + tw(d, "Don’t have an account? "), 560, "Sign up", 13, (26, 115, 232), underline=False)
    fx("web-forgot-password", c, img, t, "Forgot password?", "Click Forgot password?", "Safari")

    img, d, br = browser(["Inbox (3)", "Calendar", "Q3 plan – Docs", "Weather"], "mail.example.com/inbox")
    bars(d, 120, 160, 22, 1150, LIGHT["fill"], step=30, h=10)
    fx("web-switch-tab", c, img, br["tabs"]["Calendar"], "Calendar", "Switch to the Calendar tab.", "Chrome")


def menus_cat():
    c = "menus"
    EDIT = [("Undo Move", "⌘Z", False), ("Redo", "⇧⌘Z", False), "-", ("Cut", "⌘X", False), ("Copy", "⌘C"), ("Paste", "⌘V", False),
            ("Select All", "⌘A"), "-", "Show Clipboard", "-", "AutoFill", "Start Dictation…", "Emoji & Symbols"]
    img, d, mb = scene("Documents")
    d.rounded_rectangle(mb["Edit"], radius=4 * S, fill=LIGHT["fill"])
    T(d, mb["Edit"][0] / S + 7, 5, "Edit", 13)
    m = menu(d, mb["Edit"][0] / S, 25, EDIT)
    fx("menu-copy-between-disabled", c, img, m["Copy"], "Copy", "Choose Copy from the Edit menu.", "Finder")

    img, d, mb = scene("Documents", (300, 120, 1200, 800))
    thumbs(d, 340, 200, 6, 3, 110, 110, gap=30)
    m = menu(d, mb["View"][0] / S, 25, [("as Icons", "⌘1"), ("as List", "⌘2"), ("as Columns", "⌘3"), ("as Gallery", "⌘4"), "-",
                                         ("Use Stacks", "⌃⌘0"), ("Sort By", "", True, True), ("Clean Up", "", False), ("Clean Up By", "", False, True),
                                         "-", ("Hide Sidebar", "⌃⌘S"), ("Show Preview", "⇧⌘P"), "-", ("Hide Toolbar", "⌥⌘T"),
                                         "Show All Tabs", "Show Tab Bar", "Show Path Bar", "Show Status Bar"], hl="Sort By")
    sub = menu(d, m["Sort By"][2] / S + 2, m["Sort By"][1] / S - 5,
               ["None", "Name", "Kind", "Date Last Opened", "Date Added", "Date Modified", "Date Created", "Size", "Tags"])
    fx("menu-submenu-date-modified", c, img, sub["Date Modified"], "Date Modified", "Sort by Date Modified using the Sort By submenu.", "Finder")

    img, d, mb = scene("Documents", (200, 100, 1240, 820))
    for k, n in enumerate(["Budget.xlsx", "Report.pdf", "Notes.txt", "Slides.key", "Photo.jpg"]):
        x = 260 + k * 150
        if n == "Report.pdf":
            d.rounded_rectangle(pt(x - 10, 160, x + 110, 290), radius=8 * S, fill=LIGHT["sel"])
        ic(d, "doc", (x + 50) * S, 210 * S, 36 * S, (140, 160, 200), None)
        T(d, x + 50 - tw(d, n, 12) / 2, 260, n, 12)
    m = menu(d, 470, 250, ["Open", ("Open With", "", True, True), "-", "Move to Bin", "-", "Get Info", "Rename", "Compress “Report.pdf”",
                           "Duplicate", "Make Alias", "Quick Look", "-", "Copy", "Share…", "-", "Tags…", "-", ("Quick Actions", "", True, True)])
    fx("menu-context-compress", c, img, m["Compress “Report.pdf”"], "Compress “Report.pdf”", "Compress Report.pdf from the right-click menu.", "Finder")

    img, d, mb = scene("Shopping list", menus=("Notes", "File", "Edit", "Format", "View", "Window", "Help"))
    bars(d, 400, 150, 20, 850, LIGHT["fill"], step=28, h=10)
    m = menu(d, mb["Format"][0] / S, 25, ["Title", "Heading", "Subheading", "Body", "Monostyled", "-", ("Font", "", True, True),
                                           ("Text", "", True, True), ("Indentation", "", True, True), "-", ("Checklist", "⇧⌘L"),
                                           ("Mark as Checked", "⇧⌘U", False), ("Table", "⌥⌘T")], hl="Font")
    sub = menu(d, m["Font"][2] / S + 2, m["Font"][1] / S - 5, [("Show Fonts", "⌘T"), ("Bold", "⌘B"), ("Italic", "⌘I"), ("Underline", "⌘U"),
                                                              ("Strikethrough", "", False), "-", ("Bigger", "⌘+"), ("Smaller", "⌘-"), "-",
                                                              ("Copy Style", "⌥⌘C", False), ("Paste Style", "⌥⌘V", False)])
    fx("menu-font-underline", c, img, sub["Underline"], "Underline", "Choose Format > Font > Underline.", "Notes")

    img, d, mb = scene("Inbox", menus=MAIL)
    bars(d, 150, 150, 24, 1100, LIGHT["fill"], step=28, h=10)
    ic(d, "refresh", 1320 * S, 12.5 * S, 6 * S, (30, 30, 30), None)
    m = menu(d, 1080, 25, [("Wi-Fi", "", False), "Known Network", "HomeNet", "-", ("Other Networks", "", False), "HomeNet-5G",
                           "HomeNet-Guest", "Cafe Guest", "Pixel_7421", ("Other…", "", True, True), "-", "Wi-Fi Settings…"], w=330)
    fx("menu-wifi-network", c, img, m["HomeNet-5G"], "HomeNet-5G", "Join the HomeNet-5G network from the Wi-Fi menu.", "Mail")

    img, d, br = browser(["Inbox (3)", "Calendar"], "mail.example.com/inbox")
    bars(d, 120, 160, 22, 900, LIGHT["fill"], step=30, h=10)
    m = menu(d, 1040, 132, [("New Tab", "⌘T"), ("New Window", "⌘N"), ("New Incognito Window", "⇧⌘N"), "-",
                            ("Passwords and autofill", "", True, True), ("History", "", True, True), ("Cast…", "", False),
                            ("Downloads", "⇧⌘J"), ("Bookmarks and lists", "", True, True), "-", ("Print…", "⌘P"),
                            ("Find and edit", "", True, True), ("More tools", "", True, True), "-", "Settings", ("Help", "", True, True)])
    fx("menu-chrome-downloads", c, img, m["Downloads"], "Downloads", "Open Downloads from the Chrome menu.", "Chrome")


def absent_target():
    c = "absent-target"
    img, d, _ = scene("Documents", (200, 100, 1240, 780))
    icons(d, ["list", "grid", "sort", "share", "gear", "trash", "magnifier"], 1060, 126, 7, 26, LIGHT["icon"], LIGHT["chrome"])
    thumbs(d, 240, 170, 6, 3, 130, 150, gap=30)
    fx("absent-export", c, img, None, "Export", "Click the Export button.", "Finder")

    img, r = settings_long([s for s in SETTINGS_ALL if s != "Bluetooth"])
    fx("absent-bluetooth", c, img, None, "Bluetooth", "Click Bluetooth in the sidebar.", "System Settings")

    img, d, br = browser(["Daily News"], "news.example.com")
    T(d, 120, 150, "Daily News", 28)
    for i in range(12):
        T(d, 120, 210 + i * 50, f"Headline {i + 1}: council approves new cycle lanes", 16)
    fx("absent-cookie-accept", c, img, None, "Accept all", "Click Accept all on the cookie banner.", "Chrome")

    img, d, _ = scene("Bin")
    panel(d, (520, 300, 920, 440))
    T(d, 545, 322, "Are you sure you want to permanently erase", 13)
    T(d, 545, 342, "the items in the Bin?", 13)
    B(d, 700, 395, "Cancel")
    B(d, 790, 395, "Empty Bin", kind="primary")
    fx("absent-save-in-alert", c, img, None, "Save", "Click Save.", "Finder")

    img, d, mb = scene("Documents")
    m = menu(d, mb["Edit"][0] / S, 25, [("Undo", "⌘Z"), ("Redo", "⇧⌘Z", False), "-", ("Cut", "⌘X"), ("Copy", "⌘C"), ("Paste", "⌘V"),
                                         ("Select All", "⌘A"), "-", "Show Clipboard", "-", "Start Dictation…", "Emoji & Symbols"])
    fx("absent-paste-match-style", c, img, None, "Paste and Match Style", "Choose Paste and Match Style from the Edit menu.", "Finder")

    img, d, _ = scene("Slack", (160, 60, 1300, 860), menus=SLACK)
    d.rectangle(pt(161, 113, 400, 858), fill=(63, 14, 64))
    rows(d, 170, 130, ["Threads", "Drafts & sent", "# general", "# design"], w=220, h=28, c=(220, 205, 222))
    T(d, 430, 128, "# design", 16)
    icons(d, ["person", "info"], 1220, 136, 8, 34, LIGHT["icon"], LIGHT["win"])
    for i in range(9):
        bars(d, 480, 172 + i * 70, 2, 700, LIGHT["fill"], step=18, h=9, seed=i)
    fx("absent-huddle", c, img, None, "Huddle", "Start a huddle with the Huddle button.", "Slack")

    img, d, _ = scene("main.py — zap", (60, 40, 1380, 880), DARK, menus=CODE, tb=36)
    d.rectangle(pt(109, 77, 380, 856), fill=(37, 37, 38))
    for i in range(26):
        d.rounded_rectangle(pt(420, 96 + i * 27, 540 + (i * 53) % 420, 104 + i * 27), radius=4 * S, fill=(86, 156, 214))
    d.rectangle(pt(61, 856, 1379, 879), fill=(24, 24, 24))
    x = 1370
    for s in reversed(["Ln 42, Col 7", "Spaces: 4", "UTF-8", "LF", "Python"]):
        x -= tw(d, s, 11) + 18
        T(d, x + 9, 861, s, 11, (118, 118, 118))
    fx("absent-go-live", c, img, None, "Go Live", "Click Go Live in the status bar.", "VS Code")

    img, d, _ = scene("Photos", menus=("Photos", "File", "Edit", "Image", "View", "Window", "Help"))
    icons(d, ["gear", "trash", "magnifier", "share"], 1150, 96, 9, 38, LIGHT["icon"], LIGHT["chrome"])
    thumbs(d, 160, 150, 4, 3, 260, 200, gap=20)
    fx("absent-heart-icon", c, img, None, "", "Mark this photo as a favourite with the heart icon.", "Photos", "icon",
       "favourite (heart) icon; there is none on this screen")

    img, d, _ = scene("Calendar", menus=CAL)
    for k, s in enumerate(["Day", "Month", "Year"]):
        B(d, 640 + k * 70, 84, s, kind=((232, 232, 234) if s == "Month" else (255, 255, 255), (30, 30, 30), (200, 200, 200)), w=70, h=24, size=12, radius=4)
    week(d, 121, 122, 1319, 839)
    fx("absent-week-view", c, img, None, "Week", "Switch to Week view by clicking Week.", "Calendar")

    img, d, rb, _ = excel()
    fx("absent-pivot-table", c, img, None, "PivotTable", "Click PivotTable in the ribbon.", "Excel")


def edge_cases():
    for make in (duplicate_labels, modal_dialog, popup_covering, tiny_icons, similar_icons, dark_mode, dense_ui, web_page, menus_cat, absent_target):
        make()
    print(SEQ[0] - 13, "edge-case fixtures in", OUT)


if __name__ == "__main__":
    main()
