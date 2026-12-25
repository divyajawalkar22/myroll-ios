#!/usr/bin/env python3
"""Prints the UDID of an available iPhone simulator on the newest installed iOS runtime.

Usage: pick-simulator.py [medium|large]    # large is a Pro Max, for the App Store pictures
"""
import json
import re
import subprocess
import sys

data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
best = None
wants_max = "large" in sys.argv[1:]
for runtime, devices in data["devices"].items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    if version < (17, 0):
        continue
    for device in devices:
        name = device["name"]
        if not name.startswith("iPhone") or "SE" in name:
            continue
        # Prefer newest iOS, then a "Pro" model (good screenshot size).
        score = (version, "Pro" in name and ("Max" in name) == wants_max)
        if best is None or score > best[0]:
            best = (score, device["udid"], name, version)

if best is None:
    sys.exit("No iPhone simulator with iOS 17+ found")
print(f"Using {best[2]} (iOS {best[3][0]}.{best[3][1]})", file=sys.stderr)
print(best[1])
