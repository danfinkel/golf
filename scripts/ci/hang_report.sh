#!/bin/bash
# Prints the slow steps of the acceptance tests and what the app was doing
# whenever watch_for_hangs.sh caught it busy.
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

for file in "$samples"/*.txt; do
  [ -f "$file" ] || continue
  echo
  echo "=== $(basename "$file" .txt): the app's own code on the main thread"
  # The first thread listed is the main one; keep the frames from the app.
  awk '/^Call graph:/ {on = 1; next} on && /^ +[0-9]+ Thread_/ {if (++threads > 1) exit} on' "$file" > /tmp/main-thread.txt
  grep -E '\(in GolfDash|\(in SwiftData\)|TrackManKit' /tmp/main-thread.txt | cut -c1-260 | head -60
  echo "--- where the time went"
  sed -n '/Sort by top of stack/,/^$/p' "$file" | cut -c1-200 | head -25
done
exit 0
