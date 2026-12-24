"""Reads `simctl list devices available --json` on stdin; prints one iPhone's UDID.

Pass part of a name, like "Pro Max", to pick that kind of iPhone.
"""
import json
import sys

wanted = sys.argv[1] if len(sys.argv) > 1 else ""
devices = json.load(sys.stdin)["devices"]


def version(runtime):
    tail = runtime.rsplit("iOS-", 1)[-1]
    return tuple(int(part) for part in tail.split("-") if part.isdigit())


for runtime in sorted((r for r in devices if ".iOS-" in r), key=version, reverse=True):
    phones = [d for d in devices[runtime] if d["name"].startswith("iPhone") and "SE" not in d["name"] and wanted in d["name"]]
    # Prefer the plain current model (e.g. "iPhone 17") over Pro, Max or Air.
    phones.sort(key=lambda d: (len(d["name"]), d["name"]))
    if phones:
        print(phones[0]["udid"])
        print("Using %s on %s" % (phones[0]["name"], runtime), file=sys.stderr)
        sys.exit(0)
sys.exit("No iPhone simulator found")
