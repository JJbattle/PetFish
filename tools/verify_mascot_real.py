#!/usr/bin/env python3
"""Diff the desktop with/without the mascot overlay.

Captures a baseline, launches the real (per-pixel-transparent, always-on-top)
mascot window, captures again, kills it, and saves the absolute difference.
If transparency works the diff contains only the character's silhouette (no
rectangular window); if it is blank the mascot did not render.

Usage:
    python -I tools/verify_mascot_real.py [godot_exe] [out_prefix] [seconds]
"""
import subprocess
import sys
import time

from PIL import ImageGrab, ImageChops

GODOT = r"I:/Godot/Godot_v4.7.2-stable_win64.exe"
GAME = r"i:/PetFish/game"
OUT = r"i:/PetFish/tools/_debug/mascot_real"
SECONDS = 6.0


def main():
    godot = sys.argv[1] if len(sys.argv) > 1 else GODOT
    out = sys.argv[2] if len(sys.argv) > 2 else OUT
    seconds = float(sys.argv[3]) if len(sys.argv) > 3 else SECONDS

    print("baseline...", flush=True)
    base = ImageGrab.grab().convert("RGB")
    base.save(out + "_base.png")

    cmd = [godot, "--path", GAME, "--rendering-driver", "opengl3",
           "res://mascot.tscn"]
    print("launching:", " ".join(cmd), flush=True)
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL)
    try:
        time.sleep(seconds)
        with_pet = ImageGrab.grab().convert("RGB")
        with_pet.save(out + "_with.png")
    finally:
        subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                       capture_output=True)
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()

    diff = ImageChops.difference(base, with_pet)
    diff.save(out + "_diff.png")
    bbox = diff.getbbox()
    print("diff bbox:", bbox, "size", diff.size, flush=True)
    if bbox:
        w = bbox[2] - bbox[0]
        h = bbox[3] - bbox[1]
        print(f"changed region: {w}x{h} px", flush=True)
    print("done", flush=True)


if __name__ == "__main__":
    main()
