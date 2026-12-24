#!/bin/bash
# Prints the slow steps of the acceptance tests and what the app was doing
# whenever watch_for_hangs.sh caught it frozen or busy.
# Usage: hang_report.sh <samples folder> <xcodebuild log>
samples="$1"
log="$2"

echo "Test steps that took 15 seconds or more:"
awk '
  /Test Case .* started/ { name = $0; last = 0; step = "" }
  /^ +t = +[0-9.]+s/ {
    line = $0
    sub(/^ +t = +/, "", line)
    now = line + 0
    if (now - last >= 15) printf "%6.0fs  from t=%.0fs  %s\n", now - last, last, step
    last = now
    sub(/^[0-9.]+s +/, "", line)
    step = line
  }
  /Test Case .* (passed|failed)/ { print substr($0, 1, 160) }
' "$log" 2>/dev/null

for list in "$samples"/*.ps; do
  [ -f "$list" ] || continue
  name="${list%.ps}"
  file="$name.txt"
  echo
  echo "=== $(basename "$name") (UTC): busiest processes"
  cut -c1-200 "$list"
  if [ ! -s "$file" ]; then
    echo "No sample:"; tail -3 "$name.err"
    continue
  fi
  # The first thread listed is the main one.
  awk '/^Call graph:/ {on = 1; next} on && /^ +[0-9]+ Thread_/ {if (++threads > 1) exit} on' "$file" > /tmp/main-thread.txt
  echo "--- the app's own code on the main thread"
  grep -E '\(in GolfDash|\(in SwiftData\)|TrackManKit' /tmp/main-thread.txt | sed -E 's/^[ +!:|]+//' | cut -c1-160 | head -30
  echo "--- the innermost frames on the main thread"
  # Without the tree's indentation, which runs to hundreds of characters.
  tail -15 /tmp/main-thread.txt | sed -E 's/^[ +!:|]+//' | cut -c1-160
  echo "--- where the time went, all threads"
  sed -n '/Sort by top of stack/,/^$/p' "$file" | cut -c1-200 | head -20
done
exit 0
