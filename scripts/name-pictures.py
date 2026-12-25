"""Copies pictures exported from an .xcresult under the names the UI tests gave them.

Usage: name-pictures.py <export folder> <target folder>
"""
import json
import pathlib
import shutil
import sys

source, target = map(pathlib.Path, sys.argv[1:3])
for test in json.loads((source / "manifest.json").read_text()):
    for item in test.get("attachments", []):
        file = source / item["exportedFileName"]
        name = item.get("suggestedHumanReadableName", file.name)
        if file.suffix.lower() in {".png", ".jpg", ".jpeg", ".heic"} and name.startswith(("sort-", "screen-", "store-")):
            # "sort-details_0_<uuid>.png" becomes "ui-sort-details.png".
            shutil.copy(file, target / f"ui-{name.split('_')[0]}{file.suffix}")
