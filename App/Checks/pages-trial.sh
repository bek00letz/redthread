#!/bin/bash
# Opens an invented Pages document with the real app and the real Pages, and checks that nothing is left behind.
# It starts Pages and shows windows, so run it only when nobody is working on this Mac. Pages has to be closed.
#
# Usage: pages-trial.sh path/to/The.app [document.pages]
#   The.app        a Debug build. The one people get can't be told to keep to a folder of its own.
#   document.pages one made by hand, with invented words, a comment, a tracked change and a text box. No script can put
#                  comments and changes into a document.
#
# The first time, macOS asks twice: whether the Terminal may use Pages, to make the document, and whether the app may.
set -euo pipefail

app="$1"; given="${2:-}"
binary="$app/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$app/Contents/Info.plist")"
folder="pages-trial"; work=$(mktemp -d); failures=0; process=""

ids=("com.apple.Pages" "com.apple.iWork.Pages"); pages=""
runs() { for id in "${ids[@]}"; do [[ -z "$(lsappinfo find "bundleid=$id")" ]] || return 0; done; return 1; }
for id in "${ids[@]}"; do
  if [[ -z "$pages" && -n "$(mdfind "kMDItemCFBundleIdentifier == '$id'" | head -1)" ]]; then pages="$id"; fi
done
[[ -n "$pages" ]] || { echo "Pages isn't on this Mac."; exit 1; }
if runs; then echo "Close Pages first. This must not touch anything that is open in it."; exit 1; fi

clean() { [[ -z "$process" ]] || kill "$process" 2>/dev/null || true; rm -rf "$work"; }
trap clean EXIT

check() { if eval "$2"; then echo "  yes  $1"; else echo "  NO   $1"; failures=$((failures + 1)); fi; }
# A document is a file or a folder.
print() { find "$1" -type f -print0 | sort -z | xargs -0 shasum | shasum; }
gone() { for _ in $(seq 40); do runs || return 0; sleep 0.5; done; return 1; }

document="$work/The Late Boat.pages"
if [[ -n "$given" ]]; then
  cp -R "$given" "$document"
else
  osascript - "$pages" "$document" <<'SCRIPT' >/dev/null
on run {pages, place}
  using terms from application id "com.apple.iWork.Pages"
    tell application id pages
      set boat to make new document
      set body text of boat to "Chapter 1" & return & "The late boat came in at nine." & return & "Orla carried the lamp." & return & "Chapter 2" & return & "By morning the tide had turned."
      tell boat to make new text item with properties {object text:"High water at six."}
      save boat in POSIX file place
      close boat saving no
      quit
    end tell
  end using terms from
end run
SCRIPT
  gone || { echo "Pages didn't quit after making the document."; exit 1; }
fi
before=$(print "$document")

round() {
  echo "$1"
  : >"$work/front"
  open -n -a "$app" "$document" --args -RehearsalFolder "$folder" -RehearsalStart fresh -RehearsalPages real -OpeningWordFiles start-writing
  sleep 1
  process=$(pgrep -nf "^$binary")
  ( while true; do lsappinfo info -only bundleid "$(lsappinfo front)" >>"$work/front"; sleep 0.2; done ) &
  watcher=$!
  read -r -p "  Answer what macOS asks. Press Return once the book is open, or once the app says why not. " _
  kill "$watcher" 2>/dev/null || true; wait "$watcher" 2>/dev/null || true
  check "Pages never came to the front" '! grep -qi "com.apple.*pages" "$work/front"'
  check "The document is unchanged" '[[ "$(print "$document")" == "$before" ]]'
}

result() {
  kill "$process" 2>/dev/null || true
  for _ in $(seq 20); do kill -0 "$process" 2>/dev/null || break; sleep 0.5; done
  "$binary" -RehearsalFolder "$folder" -RehearsalTask report >"$work/found" 2>/dev/null &
  process=$!
  for _ in $(seq 60); do grep -q '^done' "$work/found" && break; sleep 0.5; done
  process=""
  check "No copy is left" 'grep -q "^copies 0" "$work/found"'
  if [[ -z "$given" ]]; then
    for words in "The late boat came in at nine." "Orla carried the lamp." "By morning the tide had turned."; do
      check "In the book: $words" 'grep "^text" "$work/found" | grep -qF "$words"'
    done
    check "In the book or the report: the box" 'grep -E "^(text|report)" "$work/found" | grep -qF "High water at six."'
  fi
  echo "  What the app says about it:"
  grep -E '^(text|report)' "$work/found" | sed 's/^/    /' || true
}

round "1. Pages isn't running"
check "Pages is gone again" gone
result

echo "2. Pages is open, with this very document in it"
open -b "$pages" "$document"
read -r -p "  Press Return once Pages shows the document. " _
round "   Opening it here as well"
check "Pages still runs" runs
check "Its document is still open, and no other" '[[ "$(osascript -e "tell application id \"$pages\" to get name of every document")" == "The Late Boat"* ]] && [[ "$(osascript -e "tell application id \"$pages\" to count documents")" == 1 ]]'
result
osascript -e "tell application id \"$pages\" to quit saving no" >/dev/null || true

((failures == 0)) && echo "Everything went well." || { echo "$failures checks failed."; exit 1; }
