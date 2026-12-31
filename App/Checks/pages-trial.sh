#!/bin/bash
# Opens an invented Pages document with the real app and the real Pages, and checks that nothing is left behind.
# It starts Pages and shows windows, so run it only when nobody is working on this Mac. Pages has to be closed.
#
# Usage: pages-trial.sh path/to/The.app [document.pages]
#   The.app        a plain Debug build, not one for the window tests. The one people get can't be told to keep to a folder of its own.
#   document.pages one made by hand, with invented words, a comment, a tracked change and a text box. No script can put
#                  comments and changes into a document.
#
# The first time, macOS asks twice: whether the Terminal may use Pages, to make the document, and whether the app may.
set -euo pipefail

stop() { echo "$1"; exit 1; }

[[ -f "${1:-}/Contents/Info.plist" ]] || stop "There is no app at “${1:-}”. Give the path to a Debug build."
app="$(cd "$1" && pwd -P)"; given="${2:-}"
[[ -z "$given" || -e "$given" ]] || stop "There is no document at “$given”."
about() { /usr/libexec/PlistBuddy -c "Print $1" "$app/Contents/Info.plist"; }
[[ "$(about CFBundleIdentifier)" == *.debug ]] || stop "This is not a Debug build, so it would work with the real books. Nothing was started."
# Xcode lets an app read the whole disk when it builds it for the window tests. That would hide what the sandbox refuses.
if codesign --display --entitlements - --xml "$app" 2>/dev/null | grep -q "temporary-exception.files"; then
  stop "This build was made for the window tests and may read every file, so it would prove nothing. Use a plain Debug build. Nothing was started."
fi
binary="$app/Contents/MacOS/$(about CFBundleExecutable)"
folder="pages-trial"; work=$(mktemp -d); failures=0; process=""; watchers=(); box=""
here="$(cd "$(dirname "$0")" && pwd -P)"

ids=("com.apple.Pages" "com.apple.iWork.Pages"); pages=""
runs() { for id in "${ids[@]}"; do [[ -z "$(lsappinfo find "bundleid=$id")" ]] || return 0; done; return 1; }
# Asks macOS where an app is, without starting it.
where() {
  osascript -l JavaScript -e 'function run(given) { ObjC.import("AppKit")
    const app = $.NSWorkspace.sharedWorkspace.URLForApplicationWithBundleIdentifier(given[0])
    return app.isNil() ? "" : app.path.js }' "$1"
}
# Every running copy of exactly this app. The path is compared as it is, whatever signs are in it.
copies() {
  local id path
  while read -r id path; do if [[ "$path" == "$binary" ]]; then echo "$id"; fi; done < <(ps -axwwo pid=,comm=)
}
for id in "${ids[@]}"; do if [[ -z "$pages" && -n "$(where "$id")" ]]; then pages="$id"; fi; done
[[ -n "$pages" ]] || stop "Pages isn't on this Mac."
if runs; then stop "Close Pages first. This must not touch anything that is open in it."; fi
if [[ -n "$(copies)" ]]; then stop "This build is running already. Close it first."; fi

register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
rest() {
  local id
  for id in ${watchers[@]+"${watchers[@]}"}; do kill "$id" 2>/dev/null || true; wait "$id" 2>/dev/null || true; done
  watchers=()
}
clean() {
  rest
  [[ -z "$process" ]] || kill "$process" 2>/dev/null || true
  rm -rf "$work"
  # Otherwise the Finder would go on offering this build for Word and Pages documents.
  "$register" -u "$app" >/dev/null 2>&1 || true
}
trap clean EXIT

check() { if eval "$2"; then echo "  yes  $1"; else echo "  NO   $1"; failures=$((failures + 1)); fi; }
# A document is a file or a folder.
print() { find "$1" -type f -print0 | sort -z | xargs -0 shasum | shasum; }
gone() { for _ in $(seq 40); do runs || return 0; sleep 0.5; done; return 1; }

document="$work/The Late Boat.pages"
if [[ -n "$given" ]]; then
  cp -R "$given" "$document"
else
  echo "Pages makes the document first. It shows itself for that."
  # The dictionary has to be known before the script runs, so the identifier is written into it.
  box=$(osascript - "$document" <<SCRIPT
on run {place}
  set spot to POSIX file place
  set made to "no box"
  tell application id "$pages"
    set boat to make new document
    set body text of boat to "Chapter 1" & return & "The late boat came in at nine." & return & "Orla carried the lamp." & return & "Chapter 2" & return & "By morning the tide had turned."
    try
      tell boat to make new text item with properties {object text:"High water at six."}
      set made to "box"
    end try
    save boat in spot
    close boat saving no
    quit
  end tell
  return made
end run
SCRIPT
  ) || stop "The document could not be made. If macOS asked whether the Terminal may control Pages, allow it in System Settings, Privacy & Security, Automation. If Pages is still open, close it, then start again."
  gone || stop "Pages didn't quit after making the document. Close it, then start again."
  [[ -e "$document" ]] || stop "Pages didn't save the document. Nothing was opened."
fi
before=$(print "$document")

# Each window of Pages that came, when, and for how long.
shown() {
  awk '$1 == "seen" { if (!($2 in first)) { first[$2] = $3; size[$2] = $4 } last[$2] = $3 }
    END { for (one in first) printf "       a window of %s came after %.1f seconds and was there for %.1f\n", size[one], first[one], last[one] - first[one] }' "$work/windows"
}

round() {
  echo "$1"
  echo "  From here on, no new window of Pages should appear."
  : >"$work/front"
  osascript -l JavaScript "$here/pages-windows.js" "${ids[@]}" >"$work/windows" 2>"$work/blind" &
  watchers+=($!)
  for _ in $(seq 40); do grep -q "^ready" "$work/windows" && break; sleep 0.25; done
  grep -q "^ready" "$work/windows" || stop "The list of windows can't be read, so nobody could say whether Pages stays out of sight. $(cat "$work/blind")"
  ( while true; do lsappinfo info -only bundleid "$(lsappinfo front)" >>"$work/front" || true; sleep 0.2; done ) &
  watchers+=($!)
  open -n -a "$app" "$document" --args -RehearsalFolder "$folder" -RehearsalStart fresh -RehearsalPages real -OpeningWordFiles start-writing
  for _ in $(seq 60); do process=$(copies | tail -1); [[ -z "$process" ]] || break; sleep 0.5; done
  [[ -n "$process" ]] || stop "The app didn't start."
  read -r -p "  Answer what macOS asks. Press Return once the book is open, or once the app says why not. " _
  check "The windows were watched all the time" 'kill -0 "${watchers[0]}" 2>/dev/null'
  rest
  check "Pages never came to the front" '! grep -qi "com.apple.*pages" "$work/front"'
  check "No new window of Pages appeared" '! grep -q "^seen" "$work/windows"'
  shown
  check "The document is unchanged" '[[ "$(print "$document")" == "$before" ]]'
}

result() {
  kill "$process" 2>/dev/null || true
  for _ in $(seq 20); do kill -0 "$process" 2>/dev/null || break; sleep 0.5; done
  "$binary" -RehearsalFolder "$folder" -RehearsalTask report >"$work/found" 2>/dev/null &
  process=$!
  for _ in $(seq 60); do grep -q '^done' "$work/found" && break; sleep 0.5; done
  kill "$process" 2>/dev/null || true; wait "$process" 2>/dev/null || true
  process=""
  check "No copy is left" 'grep -q "^copies 0" "$work/found"'
  if [[ -z "$given" ]]; then
    for words in "The late boat came in at nine." "Orla carried the lamp." "By morning the tide had turned."; do
      check "In the book: $words" 'grep "^text" "$work/found" | grep -qF "$words"'
    done
    if [[ "$box" == "box" ]]; then
      check "In the book or the report: the text box" 'grep -E "^(text|report)" "$work/found" | grep -qF "High water at six."'
    else
      echo "  --   Pages wouldn't make a text box from a script, so that is not tried."
    fi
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
