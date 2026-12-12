#!/usr/bin/env python3
"""Usage: python store/bump-version.py 1.0.1   -> updates every place the version lives."""
import json
import re
import sys
from pathlib import Path

if len(sys.argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+", sys.argv[1]):
    sys.exit("Usage: bump-version.py X.Y.Z")
v = sys.argv[1]
root = Path(__file__).resolve().parent.parent

pj = root / "package.json"
data = json.loads(pj.read_text(encoding="utf-8")); data["version"] = v
pj.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

tc = root / "src-tauri" / "tauri.conf.json"
data = json.loads(tc.read_text(encoding="utf-8")); data["version"] = v
tc.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

ct = root / "src-tauri" / "Cargo.toml"
text = ct.read_text(encoding="utf-8")
text, n = re.subn(r'(?m)^version = "[^"]+"', f'version = "{v}"', text, count=1)
assert n == 1, "version line not found in Cargo.toml"
ct.write_text(text, encoding="utf-8")

lock = root / "src-tauri" / "Cargo.lock"
if lock.exists():
    text = lock.read_text(encoding="utf-8")
    text, n = re.subn(r'(name = "uca-desktop"\nversion = ")[^"]+(")', rf'\g<1>{v}\g<2>', text)
    lock.write_text(text, encoding="utf-8")
print("Version set to", v, "- MSIX version will be", v + ".0")
