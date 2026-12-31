#!/usr/bin/env python3
"""Works out which packages a change can affect. Used by .github/workflows/packages.yml.

    choose.py --since main     what the changes since main affect
    choose.py --all            every package

What depends on what is read from the packages' own Package.swift files, so there is no list to keep up to date.
A file nobody can place counts as affecting everything.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SERVICE = "Engine/Service"

# Tested on the rented Mac, together with the app, by app.yml. They still count when working out what depends on what.
WITH_THE_APP = {"Packages/ProjectSession", "Packages/ProjectEditor"}

# Files outside the packages. The first line that fits decides. It can also name one package.
EVERYTHING, ENGINE, NOTHING = "everything", "engine", "nothing"
OUTSIDE = [
    (r"\.github/workflows/packages\.yml", EVERYTHING),
    (r"Tools/PackageChecks/.*", EVERYTHING),
    (r"Engine/Fixtures/.*", EVERYTHING),
    # Older builds take turns with this package.
    (r"Tools/OlderBuild/.*", "Packages/ProjectCore"),
    (r"Engine/.*|Config/Product\.xcconfig|THIRD-PARTY-NOTICES\.md", ENGINE),
    (r"(App|Config|Design|Tools|docs|\.github)/.*|[^/]*\.md|LICENSE|\.gitignore", NOTHING),
]


def manifests(root):
    """Every package of this repository by its folder, with the folders of the packages it uses."""
    found = {}
    for file in sorted([*root.glob("Packages/*/Package.swift"), *root.glob(f"{SERVICE}/Package.swift")]):
        text = re.sub(r"^\s*//.*$", "", file.read_text(), flags=re.M)
        paths = re.findall(r'\.package\(\s*(?:name:\s*"[^"]*",\s*)?path:\s*"([^"]+)"', text)
        others = len(re.findall(r"\.package\(\s*(?:url|id):", text))
        if len(paths) + others != text.count(".package("):
            raise SystemExit(f"{file}: a dependency is written in a way choose.py doesn't understand.")
        folder = file.parent.relative_to(root).as_posix()
        found[folder] = {os.path.normpath(os.path.join(folder, path)) for path in paths}
    for folder, uses in found.items():
        if missing := uses - found.keys():
            raise SystemExit(f"{folder} uses {', '.join(sorted(missing))}, which isn't here.")
    return found


def in_order(uses):
    """Those that are used come before those that use them."""
    order = []

    def visit(folder):
        if folder not in order:
            for other in sorted(uses[folder]):
                visit(other)
            order.append(folder)

    for folder in sorted(uses, key=lambda folder: (folder == SERVICE, folder)):
        visit(folder)
    return order


def affected(uses, changed):
    """The packages to test, in order, and whether the engine itself has to be checked."""
    touched, reached, engine = set(), set(), False

    def spread(folder):
        if folder not in reached:
            reached.add(folder)
            for other, its in uses.items():
                if folder in its:
                    spread(other)

    for path in changed:
        folder = next((folder for folder in uses if path.startswith(folder + "/")), None)
        if folder and folder != SERVICE:
            # Tests are seen by nobody else.
            if path.startswith(f"{folder}/Tests/"):
                touched.add(folder)
            else:
                spread(folder)
            continue
        effect = next((effect for pattern, effect in OUTSIDE if re.fullmatch(pattern, path)), EVERYTHING)
        touched |= {effect} & uses.keys()
        if effect == EVERYTHING:
            touched |= uses.keys()
        if effect in (EVERYTHING, ENGINE):
            engine = True
            touched |= {SERVICE} & uses.keys()
    return [folder for folder in in_order(uses) if folder in (touched | reached) - WITH_THE_APP], engine


def changes(since):
    # Both names of a file that moved, and every name as it is.
    out = subprocess.run(
        ["git", "diff", "--name-only", "--no-renames", "-z", since, "HEAD"], cwd=ROOT, check=True, capture_output=True, text=True
    ).stdout
    return [path for path in out.split("\0") if path]


def main():
    parser = argparse.ArgumentParser(description="Works out which packages a change can affect.")
    which = parser.add_mutually_exclusive_group(required=True)
    which.add_argument("--since", help="a commit to compare with")
    which.add_argument("--all", action="store_true")
    options = parser.parse_args()
    uses = manifests(ROOT)
    if options.all:
        packages, engine = [folder for folder in in_order(uses) if folder not in WITH_THE_APP], True
    else:
        packages, engine = affected(uses, changes(options.since))
    names = [Path(folder).name if folder != SERVICE else "EngineService" for folder in packages]
    print("Packages to test:", ", ".join(names) or "none", file=sys.stderr)
    print("The engine itself:", "yes" if engine else "no", file=sys.stderr)
    print(f"packages={json.dumps(packages)}")
    print(f"engine={json.dumps(engine)}")


if __name__ == "__main__":
    main()
