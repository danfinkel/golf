#!/bin/bash
# Samples the app's stack whenever it keeps a core busy, so a freeze in the
# acceptance tests says what the app was doing. Runs in the background next
# to xcodebuild; hang_report.sh prints what it caught.
# Usage: watch_for_hangs.sh <output folder>
out="$1"
mkdir -p "$out"
busy=0
taken=0
while [ "$taken" -lt 12 ]; do
  sleep 5
  # The simulator's apps are ordinary processes on the Mac.
  read -r pid cpu < <(ps -Ao pid=,pcpu=,comm= | awk '/GolfDash\.app\/GolfDash$/ {print $1, int($2); exit}')
  if [ -n "$pid" ] && [ "$cpu" -ge 70 ]; then
    busy=$((busy + 1))
  else
    busy=0
  fi
  # About 20 seconds without a rest, then again every 20 while it lasts.
  if [ "$busy" -ge 4 ]; then
    busy=0
    taken=$((taken + 1))
    sample "$pid" 3 -file "$out/$(date -u +%H%M%S)-cpu$cpu.txt" > /dev/null 2>&1 || true
  fi
done
