#!/usr/bin/env python3
"""Fails when something that may stand in one place only stands anywhere else. Used by .github/workflows/packages.yml.

The helper can't tell whether the author clicked. So in all of the app there is one place that notes a yes, behind the
button of the question. The same holds for the network and the keychain, and for the menu of a button, so that none has a
single entry. Tests have their own rules and aren't looked at.
"""
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from off_screen import without_comments

ROOT = Path(__file__).resolve().parents[2]
ONLINE = "Packages/OnlineModels/Sources"
CLICK = "Packages/ModelPages/Sources/ModelPages/ConsentButton.swift"
WORDING = "Packages/ModelPages/Sources/ModelPages/WordingHelp.swift"
# Answers instead of the helper in window tests, so it reads what the button sends.
REHEARSAL = "App/Sources/RehearsalModels.swift"
MENUS = "Packages/ProjectEditor/Sources/ProjectEditor/MenuItems.swift"
# The menu of a right click on a board, for VoiceOver.
BOARD_MENUS = ("Packages/BoardSurface/Sources/BoardSurface/Speaking.swift",)
# What it is, what it looks like in code, where it may be, and who only passes it on or defines it.
RULES = [
    ("notes the author's yes, or that they want more read", r"\bsayYes\b|\breadOn\b", CLICK,
     (f"{ONLINE}/OnlineModels/Messages.swift", f"{ONLINE}/OnlineModels/Wire.swift", f"{ONLINE}/OnlineHelper/Helper.swift", REHEARSAL)),
    ("lets a few more words go, for a question the author asks themselves", r"\balsoThese\b", WORDING,
     (f"{ONLINE}/OnlineModels/Messages.swift", f"{ONLINE}/OnlineModels/Wire.swift", f"{ONLINE}/OnlineHelper/Helper.swift", REHEARSAL)),
    ("goes online", r"\bURLSession\w*\b|\bNWConnection\b|\bNWListener\b|\bimport\s+Network\b|\bCFSocket\w*\b|\bcontentsOf:\s*URL\(string", f"{ONLINE}/OnlineHelper/Transport.swift", ()),
    ("uses the keychain", r"\bSecItem\w+\b|\bSecKeychain\w*\b", f"{ONLINE}/KeychainKeys/KeychainKeys.swift", ()),
    ("makes the real keychain's keys", r"\bKeychainKeys\b", "App/Sources/OnlineParts.swift", (f"{ONLINE}/KeychainKeys/KeychainKeys.swift", "Packages/OnlineModels/Package.swift")),
    ("opens a menu from a button, or does the only thing in it", r"\.popUp\(", MENUS, BOARD_MENUS),
]


def is_looked_at(path):
    return path.endswith(".swift") and "/Tests/" not in path and not path.startswith("Tools/")


def left_out(files):
    """Whatever is for tests of the app's window has to be left out of the app people get, from its first line to its last."""
    found = []
    for path, text in files.items():
        if re.fullmatch(r"App/Sources/Rehearsal\w*\.swift", path):
            lines = [line.strip() for line in without_comments(text, ".swift").split("\n") if line.strip()]
            inside = lines[1:-1]
            depth, ends = 1, False
            for line in inside:
                depth += line.startswith("#if") - line.startswith("#endif")
                ends = ends or depth < 1 or depth == 1 and line.startswith("#else")
            if not lines or lines[0] != "#if DEBUG" or lines[-1] != "#endif" or ends:
                found.append((path, 1, "is for window tests, so all of it has to stand between #if DEBUG and #endif"))
    if REHEARSAL not in files:
        found.append((REHEARSAL, 1, "should be the invented service, and isn't there"))
    return found


def problems(files, rules=RULES):
    """`files` is path and text. Each problem as path, line and what is wrong."""
    files, found = {path: without_comments(text, ".swift") for path, text in files.items() if is_looked_at(path)}, []
    for what, pattern, place, others in rules:
        for path, text in files.items():
            if path != place and path not in others:
                found += [(path, number, f"{what}. Only {place} may") for number, line in enumerate(text.split("\n"), 1) if re.search(pattern, line)]
        # A rule about a place that is gone would hold for ever and mean nothing.
        if not re.search(pattern, files.get(place, "")):
            found.append((place, 1, f"should be the one place that {what}, and isn't"))
    return found


def main():
    listed = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "App", "Packages"], cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout
    files = {path: (ROOT / path).read_text(errors="replace") for path in sorted(set(listed.split("\0"))) if is_looked_at(path) and (ROOT / path).is_file()}
    found = problems(files) + left_out(files)
    for path, line, what in found:
        print(f"::error file={path},line={line}::{path}:{line} {what}.")
    print(f"{len(files)} files looked at, {len(found)} {'problem' if len(found) == 1 else 'problems'}.")
    return 1 if found or not files else 0


if __name__ == "__main__":
    sys.exit(main())
