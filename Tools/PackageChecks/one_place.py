#!/usr/bin/env python3
"""Fails when something that may stand in one place only stands anywhere else. Used by .github/workflows/packages.yml.

The helper can't tell whether the author clicked. So in all of the app there is one place that notes a yes, behind the
button of the question. The same holds for the network and the keychain. Tests have their own rules and aren't looked at.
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
# What it is, what it looks like in code, where it may be, and who only passes it on or defines it.
RULES = [
    ("notes the author's yes, or that they want more read", r"\bsayYes\b|\breadOn\b", CLICK,
     (f"{ONLINE}/OnlineModels/Messages.swift", f"{ONLINE}/OnlineModels/Wire.swift", f"{ONLINE}/OnlineHelper/Helper.swift")),
    ("goes online", r"\bURLSession\w*\b|\bNWConnection\b|\bNWListener\b|\bimport\s+Network\b|\bCFSocket\w*\b|\bcontentsOf:\s*URL\(string", f"{ONLINE}/OnlineHelper/Transport.swift", ()),
    ("uses the keychain", r"\bSecItem\w+\b|\bSecKeychain\w*\b", f"{ONLINE}/KeychainKeys/KeychainKeys.swift", ()),
    ("makes the real keychain's keys", r"\bKeychainKeys\b", "App/Sources/OnlineParts.swift", (f"{ONLINE}/KeychainKeys/KeychainKeys.swift", "Packages/OnlineModels/Package.swift")),
]


def is_looked_at(path):
    return path.endswith(".swift") and "/Tests/" not in path and not path.startswith("Tools/")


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
    found = problems(files)
    for path, line, what in found:
        print(f"::error file={path},line={line}::{path}:{line} {what}.")
    print(f"{len(files)} files looked at, {len(found)} {'problem' if len(found) == 1 else 'problems'}.")
    return 1 if found or not files else 0


if __name__ == "__main__":
    sys.exit(main())
