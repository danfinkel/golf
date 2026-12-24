#!/bin/bash
# Prints the UDID of an available iPhone simulator on the newest iOS runtime,
# so CI doesn't depend on a device name that changes with each Xcode.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
xcrun simctl list devices available --json | python3 "$here/pick_simulator.py" "$@"
