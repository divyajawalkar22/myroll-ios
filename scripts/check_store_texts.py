"""Checks the App Store texts against Apple's limits and rules. Usage: python scripts/check_store_texts.py

Limits checked on Apple's pages on 2026-12-25, see docs/app-store/ANSWERS.md.
"""
import pathlib
import re
import sys

FOLDER = pathlib.Path(__file__).parent.parent / "docs/app-store/texts"
CHARACTERS = {"name": 30, "subtitle": 30, "promotional_text": 170, "description": 4000, "whats_new_next_update": 4000,
              "pro_display_name": 30, "pro_description": 45}
BYTES = {"keywords": 100, "review_notes": 4000}
# No prices and no other mobile platforms (2.3.7, 2.3.10).
BANNED = re.compile(r"[$€£₹]|\bUSD\b|\bINR\b|android|google|play store|samsung", re.IGNORECASE)

problems = []
for name, limit in {**CHARACTERS, **BYTES}.items():
    text = (FOLDER / f"{name}.txt").read_text(encoding="utf-8").strip()
    size, unit = (len(text.encode()), "bytes") if name in BYTES else (len(text), "characters")
    print(f"{name}: {size} of {limit} {unit}")
    if not text or size > limit:
        problems.append(f"{name} is empty or too long")
    if found := BANNED.search(text):
        problems.append(f"{name} contains '{found.group()}'")

words = (FOLDER / "keywords.txt").read_text(encoding="utf-8").strip().split(",")
title = (FOLDER / "name.txt").read_text(encoding="utf-8").lower()
problems += [f"keyword '{word}' is too short, repeated or already in the name"
             for word in words if len(word) < 3 or words.count(word) > 1 or word in title]
sys.exit("\n".join(problems) if problems else None)
