#!/bin/bash
# Kills the real, sandboxed app while it is typing, starts it again and compares.
# Everything but the last few seconds has to be there, in order, with nothing twice.
#
# Usage: kill-while-typing.sh path/to/The.app [rounds]
set -euo pipefail

binary="$1/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$1/Contents/Info.plist")"
rounds="${2:-8}"
allowed_seconds=3
work=$(mktemp -d)
failures=0

# What the app said, and where it stopped if it crashed by itself.
explain() {
  echo "What the app said:"; tail -20 "$work/errors"
  sleep 3
  report=$(find ~/Library/Logs/DiagnosticReports -name '*.ips' -newer "$work/start" 2>/dev/null | head -1)
  [[ -z "$report" ]] || tail -n +2 "$report" | jq -r '
    .exception, .asi, (.threads[] | select(.triggered) | .frames[:24][] | "\(.symbol // "?") \(.sourceFile // ""):\(.sourceLine // "")")'
}

for round in $(seq "$rounds"); do
  named=(); kind="without a name"
  if ((round % 2 == 0)); then named=(-RehearsalNamed yes); kind="with a file"; fi
  common=(-RehearsalFolder "kill-$round")

  touch "$work/start"
  "$binary" "${common[@]}" -RehearsalStart fresh -RehearsalTask type ${named[@]+"${named[@]}"} >"$work/typed" 2>"$work/errors" &
  process=$!
  # Between 4 and 24 seconds, so that some land in the middle of a save.
  sleep "$((4 + RANDOM % 20)).$((RANDOM % 10))"
  killed_at=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
  if ! kill -9 "$process" 2>/dev/null; then
    echo "Round $round, $kind: the app stopped by itself"
    explain; failures=$((failures + 1)); continue
  fi
  wait "$process" 2>/dev/null || true

  "$binary" "${common[@]}" -RehearsalTask report >"$work/found" 2>>"$work/errors" &
  process=$!
  for _ in $(seq 60); do grep -q '^done' "$work/found" && break; sleep 0.5; done
  kill -9 "$process" 2>/dev/null || true
  wait "$process" 2>/dev/null || true

  if ! awk -v killed="$killed_at" -v allowed="$allowed_seconds" -v round="$round" -v kind="$kind" '
    FNR == NR { if ($1 == "typed") { time[$2] = $3; typed = $2 } next }
    $1 == "projects" { projects = $2 }
    $1 == "text" {
      for (i = 2; i <= NF; i++) if ($i != "w" (i - 1)) {
        # The kill can fall inside the last word.
        if (i == NF && index("w" (i - 1), $i) == 1) break
        printf "Round %d: word %d is \"%s\"\n", round, i - 1, $i; bad = 1; break
      }
      back = NF - 1
    }
    END {
      if (projects != 1) { printf "Round %d: %d projects came back, not 1\n", round, projects; bad = 1 }
      if (typed < 10) { printf "Round %d: only %d words were typed\n", round, typed; bad = 1 }
      lost = back < typed ? killed - time[back + 1] : 0
      printf "Round %d, %s: %d words typed, %d came back, %.1f seconds lost\n", round, kind, typed, back, lost
      exit (bad || lost > allowed)
    }' "$work/typed" "$work/found"; then
    explain; head -c 2000 "$work/found"
    failures=$((failures + 1))
  fi
done
exit $((failures > 0))
