#!/bin/bash
# Exports the screenshots the acceptance tests attached to a result bundle
# as numbered PNGs: export_screenshots.sh <result.xcresult> <output dir>
set -euo pipefail
result="$1"
out="$2"
raw="$(mktemp -d)"
mkdir -p "$out"
xcrun xcresulttool export attachments --path "$result" --output-path "$raw"
python3 - "$raw" "$out" <<'PY'
import json, os, re, shutil, sys
raw, out = sys.argv[1], sys.argv[2]
manifest = json.load(open(os.path.join(raw, "manifest.json")))
count = 0
for test in manifest:
    for item in test.get("attachments", []):
        name = item.get("suggestedHumanReadableName") or item["exportedFileName"]
        src = os.path.join(raw, item["exportedFileName"])
        if not src.lower().endswith((".png", ".jpg", ".jpeg", ".heic")):
            continue
        # xcresulttool lists some of its own failure shots without writing them.
        if not os.path.exists(src):
            print(f"Not exported: {name}")
            continue
        # "03 Rounds_0_5A1B....png" -> "03-rounds.png"; failure shots keep their own name.
        stem = re.sub(r"_\d+_[0-9A-Fa-f-]{36}$", "", os.path.splitext(name)[0])
        slug = re.sub(r"[^a-z0-9]+", "-", stem.lower()).strip("-") or "screenshot"
        ext = os.path.splitext(src)[1].lower()
        dest = os.path.join(out, slug + ext)
        n = 2
        while os.path.exists(dest):
            dest = os.path.join(out, f"{slug}-{n}{ext}")
            n += 1
        shutil.copyfile(src, dest)
        count += 1
print(f"Exported {count} screenshots to {out}")
PY
