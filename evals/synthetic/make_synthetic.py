#!/usr/bin/env python3
"""Synthetic ground fixtures: mac-like windows drawn with exact target boxes.

A private, repeatable smoke set (no real screen in it) for EvalTests, including a cookie banner,
drawn icons, and Hindi and Punjabi buttons. Real accuracy comes from harvested fixtures.
Run: python3 evals/synthetic/make_synthetic.py   (needs Pillow with raqm)
"""
import json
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


def save(name, img, box, label, instruction, target_type, app, description=""):
    img.save(os.path.join(OUT, f"{name}.png"))
    with open(os.path.join(OUT, f"{name}.json"), "w") as f:
        json.dump({"kind": "ground", "label": label, "instruction": instruction, "description": description,
                   "targetType": target_type, "app": app, "source": "synthetic", "scale": S,
                   "imageSize": [W, H], "box": [int(v) for v in box]}, f, indent=2, sort_keys=True)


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


if __name__ == "__main__":
    main()
