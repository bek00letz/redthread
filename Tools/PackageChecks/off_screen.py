#!/usr/bin/env python3
"""Fails when a package test or a tool could show itself to whoever runs it. Used by .github/workflows/packages.yml.

People work at the Mac these run on. So none of them makes or shows a window, takes the keyboard, appears in the Dock or
uses the clipboard, except in the one place that keeps all of that away from a person's Mac.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = "Packages/ProjectEditor/Tests/ProjectEditorTests/OffScreen"
# The one place, and this check with its own test.
ALLOWED = (f"{HERE}/", "Packages/ProjectEditor/Tests/OffScreen/", "Tools/PackageChecks/off_screen.py", "Tools/PackageChecks/test_off_screen.py")

WINDOW = f"makes or shows a window. Use NSWindow.forTest, and .needsScreen with bringOntoScreen() ({HERE}/Screen.swift)"
KEYBOARD = "takes the keyboard or appears in the Dock"
CLIPBOARD = f"uses the clipboard of whoever runs it. Use NSPasteboard.ofTests ({HERE}/Screen.swift)"
APPLE = {".swift", ".m", ".mm", ".h", ".c"}
CODE = [
    (r"\border(?:Front|Back|Window)\w*\b|\.order\(\s*\.|\bmakeKeyAndOrderFront\b|\bsetIsVisible\b", WINDOW),
    (r"\bNS(?:Window|Panel|Alert|OpenPanel|SavePanel|Popover|StatusBar)\s*(?:\(|\.init\b|\.system\b|\.openPanel\b|\.savePanel\b|\s+alloc\b)", WINDOW),
    (r"\b(?:beginSheet|runModal|beginModalSession|popUpContextMenu|popUpMenuPositioningItem|toggleFullScreen|deminiaturize)\w*\b|\.popUp\(", WINDOW),
    (r"\bWindowGroup\b|:\s*(?:SwiftUI\.)?App\s*\{|\bNSApplicationMain\b|\b(?:NSApp|NSApplication\.shared)\.run\(", WINDOW),
    (r"\bmakeKey(?:Window)?\(|\bsetActivationPolicy\b|\b(?:NSApp|NSApplication\.shared)\.activate\b|\bactivateIgnoringOtherApps\b", KEYBOARD),
    (r"\bCGEvent\b|\bNSRunningApplication\b|\bNSWorkspace\.shared\.open\w*\(", KEYBOARD),
    (r"\bNSPasteboard\.general\b|\bgeneralPasteboard\b|\b(?:from|to|on|board):\s*\.general\b", CLIPBOARD),
    (r"\bNSPasteboard\(\s*name:\s*\.(?:general|find|font|ruler|drag)\b", CLIPBOARD),
]
SCRIPT = [
    (r"\bosascript\b|\bscreencapture\b|(?:^|[\s;&|(\"'])(?:/usr/bin/)?open\s+-\w", WINDOW),
    (r"\bpbcopy\b|\bpbpaste\b", CLIPBOARD),
]


def looked_at(paths, is_main=lambda path: False):
    """The tests, and everything that is run by itself. What the app is made of is the app's own business."""
    def target(path):
        found = re.match(r".*?/Sources/[^/]+/", path)
        return found and found.group()

    code = [path for path in paths if Path(path).suffix in APPLE | {".py", ".sh"} and not path.startswith(ALLOWED)]
    programs = {target(path) for path in code if path.endswith("/main.swift") or is_main(path)}
    return [path for path in code if target(path) is None or target(path) in programs]


def without_comments(text, suffix):
    if suffix in APPLE:
        text = re.sub(r"/\*.*?\*/", lambda found: "\n" * found.group().count("\n"), text, flags=re.S)
        return re.sub(r"(?<!:)//.*", "", text)
    return re.sub(r"^\s*#.*", "", text, flags=re.M)


def problems(path, text):
    """Each as its line and what is wrong with it."""
    suffix = Path(path).suffix
    plain = without_comments(text, suffix)
    found = []
    for number, line in enumerate(plain.split("\n"), 1):
        found += [(number, what) for pattern, what in (CODE if suffix in APPLE else SCRIPT) if re.search(pattern, line)]
        if "bringOntoScreen(" in line and ".needsScreen" not in plain:
            found.append((number, "shows a window without saying .needsScreen"))
    return found


def main():
    listed = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "Packages", "Tools", "Engine/Service"],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout
    paths = sorted({path for path in listed.split("\0") if path and (ROOT / path).is_file()})
    read = lambda path: (ROOT / path).read_text(errors="replace")
    files = looked_at(paths, lambda path: re.search(r"^\s*@main\b", read(path), flags=re.M))
    found = [(path, line, what) for path in files for line, what in problems(path, read(path))]
    for path, line, what in found:
        print(f"::error file={path},line={line}::{path}:{line} {what}.")
    print(f"{len(files)} tests and tools looked at, {len(found)} {'problem' if len(found) == 1 else 'problems'}.")
    return 1 if found or not files else 0


if __name__ == "__main__":
    sys.exit(main())
