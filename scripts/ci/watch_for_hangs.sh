#!/bin/bash
# Samples the app's stack when it freezes during the acceptance tests, so the
# log says what it was doing. Runs in the background next to xcodebuild;
# hang_report.sh prints what it caught.
# Two signs of a freeze: the test runner reports that the app never went idle
# (which also catches an app that is stuck waiting, using no CPU), or the app
# keeps a core busy for 20 seconds.
# Usage: watch_for_hangs.sh <output folder> <xcodebuild log>
out="$1"
log="$2"
mkdir -p "$out"
busy=0
taken=0
seen=0
while [ "$taken" -lt 12 ]; do
  sleep 5
  # The simulator's apps are ordinary processes on the Mac.
  read -r pid cpu < <(ps -Awwo pid=,pcpu=,comm= | awk '/GolfDash\.app\/GolfDash$/ {print $1, int($2); exit}')
  stuck=$(grep -cE 'idle notification not received|animations complete notification not received|\(retry [0-9]+\)' "$log" 2>/dev/null)
  stuck=${stuck:-0}
  reason=""
  if [ "$stuck" -gt "$seen" ]; then reason=stuck; fi
  seen=$stuck
  if [ "${cpu:-0}" -ge 70 ]; then busy=$((busy + 1)); else busy=0; fi
  if [ "$busy" -ge 4 ]; then reason=${reason:-busy}; busy=0; fi
  [ -n "$reason" ] || continue

  taken=$((taken + 1))
  name="$out/$(date -u +%H%M%S)-$reason"
  # What else was running: a slow machine looks like a frozen app.
  { uptime; ps -Awwro pcpu,pid,comm | head -9; } > "$name.ps" 2>&1
  if [ -n "$pid" ]; then
    sample "$pid" 3 -file "$name.txt" > "$name.err" 2>&1
  else
    echo "GolfDash wasn't running" > "$name.err"
  fi
done
