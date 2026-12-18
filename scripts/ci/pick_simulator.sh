#!/bin/bash
# Prints the UDID of an available iPhone simulator on the newest iOS runtime,
# so CI doesn't depend on a device name that changes with each Xcode.
set -euo pipefail
xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
def version(runtime):
    tail = runtime.rsplit("iOS-", 1)[-1]
    return tuple(int(p) for p in tail.split("-") if p.isdigit())
ios = sorted((r for r in devices if ".iOS-" in r), key=version, reverse=True)
for runtime in ios:
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone") and "SE" not in d["name"]]
    # Prefer the plain current model (e.g. "iPhone 17") over Pro/Max/Air.
    phones.sort(key=lambda d: (len(d["name"]), d["name"]))
    if phones:
        print(phones[0]["udid"])
        print(f"Using {phones[0][\"name\"]} on {runtime}", file=sys.stderr)
        sys.exit(0)
sys.exit("No iPhone simulator found")
'
