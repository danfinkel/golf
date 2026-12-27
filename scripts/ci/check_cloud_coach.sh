#!/bin/bash
# The coach's cloud model needs a switch (Config/Social.xcconfig) and an
# entitlement (project.yml). The switch without the entitlement crashes the
# app, so both must be on or both off. See docs/app-store/apple-cloud-coach.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
switch=off
entitlement=off
if grep -Eiq '^[[:space:]]*APPLE_CLOUD_COACH_ENABLED[[:space:]]*=[[:space:]]*YES' Config/Social.xcconfig; then switch=on; fi
if grep -Eq '^[[:space:]]*com\.apple\.developer\.private-cloud-compute:[[:space:]]*true' project.yml; then entitlement=on; fi
echo "Switch: $switch. Entitlement: $entitlement."
if [ "$switch" != "$entitlement" ]; then
  echo "::error::Turn on APPLE_CLOUD_COACH_ENABLED and the private-cloud-compute entitlement together."
  exit 1
fi
