#!/usr/bin/env python3
"""
Rasterize assets/brand/zap-app-icon.svg to a 1024×1024 PNG (Android launcher,
Windows packager icon, source for macOS .icns).

Tries, in order: rsvg-convert (librsvg), ImageMagick magick, Inkscape, cairosvg.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

OUT_W = OUT_H = 1024


def normalize_png_for_macos_sips(path: Path) -> None:
    """ImageMagick often writes 16-bit RGBA; macOS sips/iconutil expect 8-bit."""
    exe = shutil.which("magick")
    if not exe:
        return
    fd, tmpp = tempfile.mkstemp(suffix=".png", prefix="zap-8bit-")
    os.close(fd)
    tmp = Path(tmpp)
    try:
        r = subprocess.run(
            [exe, str(path), "-depth", "8", str(tmp)],
            capture_output=True,
            text=True,
        )
        if r.returncode == 0 and tmp.is_file():
            tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)


def run_rsvg(src: Path, dst: Path) -> bool:
    exe = shutil.which("rsvg-convert")
    if not exe:
        return False
    r = subprocess.run(
        [exe, "-w", str(OUT_W), "-h", str(OUT_H), "-o", str(dst), str(src)],
        capture_output=True,
        text=True,
    )
    if r.returncode != 0:
        print(r.stderr or r.stdout or "rsvg-convert failed", file=sys.stderr)
        return False
    return dst.is_file()


def run_magick(src: Path, dst: Path) -> bool:
    exe = shutil.which("magick")
    if not exe:
        return False
    r = subprocess.run(
        [
            exe,
            "-background",
            "none",
            "-density",
            "256",
            str(src),
            "-resize",
            f"{OUT_W}x{OUT_H}",
            "-depth",
            "8",
            str(dst),
        ],
        capture_output=True,
        text=True,
    )
    if r.returncode != 0:
        print(r.stderr or r.stdout or "magick failed", file=sys.stderr)
        return False
    return dst.is_file()


def run_inkscape(src: Path, dst: Path) -> bool:
    exe = shutil.which("inkscape")
    if not exe:
        return False
    r = subprocess.run(
        [
            exe,
            str(src),
            "--export-type=png",
            f"--export-filename={dst}",
            "-w",
            str(OUT_W),
            "-h",
            str(OUT_H),
        ],
        capture_output=True,
        text=True,
    )
    if r.returncode != 0:
        print(r.stderr or r.stdout or "inkscape failed", file=sys.stderr)
        return False
    return dst.is_file()


def run_cairosvg(src: Path, dst: Path) -> bool:
    try:
        import cairosvg
    except ImportError:
        return False
    cairosvg.svg2png(url=str(src), write_to=str(dst), output_width=OUT_W, output_height=OUT_H)
    return dst.is_file()


def main() -> int:
    p = argparse.ArgumentParser(description="Rasterize Zap brand SVG to 1024 PNG.")
    p.add_argument("svg", type=Path)
    p.add_argument("png", type=Path)
    args = p.parse_args()
    src, dst = args.svg.resolve(), args.png.resolve()
    if not src.is_file():
        print(f"rasterize-zap-svg-icon: missing {src}", file=sys.stderr)
        return 1
    dst.parent.mkdir(parents=True, exist_ok=True)
    fd, tmpp = tempfile.mkstemp(suffix=".png", prefix="zap-raster-")
    os.close(fd)
    tmp = Path(tmpp)
    try:
        for fn in (run_rsvg, run_magick, run_inkscape, run_cairosvg):
            tmp.unlink(missing_ok=True)
            if fn(src, tmp):
                tmp.replace(dst)
                normalize_png_for_macos_sips(dst)
                return 0
    except OSError as e:
        print(f"rasterize-zap-svg-icon: {e}", file=sys.stderr)
        return 1
    finally:
        tmp.unlink(missing_ok=True)

    print(
        "rasterize-zap-svg-icon: need one of:\n"
        "  - rsvg-convert (brew install librsvg / apt install librsvg2-bin)\n"
        "  - magick (ImageMagick 7+)\n"
        "  - inkscape (CLI)\n"
        "  - pip install cairosvg (with Cairo system libs)\n",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main())
