#!/usr/bin/env python3
"""Fails when the Xcode project doesn't hold together. Used by .github/workflows/packages.yml.

Its ids are written by hand. Two branches can take the same one for different things, and git merges that without a word:
then one of the two is gone, and the app doesn't link. So every id has one meaning, everything named is there, everything
there is used, and each package the app's code imports is linked. Xcode also likes to write whose certificate it is into
the project, which is public.
"""
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROJECT = "App/App.xcodeproj/project.pbxproj"
ID = r"\b[0-9A-F]{24}\b"


def problems(project):
    """What is wrong in the text of a project.pbxproj, in words."""
    found = []
    defined = re.findall(rf"^\t\t({ID})(?: /\*.*?\*/)? = \{{(?:\s*)isa = (\w+)", project, flags=re.M)
    for one, count in Counter(one for one, _ in defined).items():
        if count > 1:
            found.append(f"{one} is there {count} times. Give one of them an id of its own")
    kinds, names = dict(defined), defaultdict(set)
    for one, name in re.findall(rf"({ID}) /\* (.*?) \*/", project):
        names[one].add(name)
    for one, all_names in names.items():
        if len(all_names) > 1:
            found.append(f"{one} stands for different things: {', '.join(sorted(all_names))}")
    named = Counter(re.findall(ID, project))
    found += [f"{one} is named and isn't there" for one in named if one not in kinds]
    # A product is named by its target and by the file that links it.
    needed = {"XCSwiftPackageProductDependency": 3}
    found += [f"{one} ({', '.join(names[one])}) isn't used everywhere it has to be" for one, kind in kinds.items() if named[one] < needed.get(kind, 2)]
    for one in re.findall(r"= \(\n(.*?)\n\t*\);", project, flags=re.S):
        found += [f"{line.strip()} is twice in one list" for line, count in Counter(one.split("\n")).items() if count > 1]
    return found


def not_linked(project, manifests, code):
    """Modules of our packages that the app's code imports, and that nothing it links brings along.

    `manifests` has the text of each Package.swift by the name of its folder. A linked package brings those it builds on.
    """
    products = set(re.findall(r"productName = \"?(\w+)\"?;\n\t\t\};", project))
    modules, linked, reached = defaultdict(set), set(), set()
    for package, manifest in manifests.items():
        for name, targets in re.findall(r'\.library\(\s*name: "(\w+)",\s*targets: \[(.*?)\]', manifest, flags=re.S):
            targets = set(re.findall(r'"(\w+)"', targets))
            modules[package] |= targets
            if name in products:
                linked |= targets
                reached.add(package)
    beneath, rest = set(), list(reached)
    while rest:
        for package in set(re.findall(r'\.package\(path: "\.\./(\w+)"\)', manifests.get(rest.pop(), ""))) - beneath:
            beneath.add(package)
            rest.append(package)
    linked = linked.union(*(modules[package] for package in beneath))
    imported = {name for text in code for name in re.findall(r"^(?:@\w+ )*import (\w+)", text, flags=re.M)}
    return sorted((imported & set().union(*modules.values())) - linked)


def personal(files):
    """Where a certificate, a team or a profile stands. `files` has each text by its path."""
    kept = "Config/Signing.xcconfig"
    found = [f"{path} belongs only on the Mac that signs. Take it out of git" for path in files if path == kept]
    for path, text in files.items():
        for name, value in re.findall(r'^\s*"?(DEVELOPMENT_TEAM|DevelopmentTeam|CODE_SIGN_IDENTITY|PROVISIONING_PROFILE\w*)(?:\[.*?\])?"?\s*=[ \t]*(.*?);?\s*$', text, flags=re.M):
            if value.strip('"') not in ("", "-") and path != kept:
                found.append(f"{path} says {name}. That belongs into {kept}, which git ignores")
    return found


def main():
    project = (ROOT / PROJECT).read_text()
    found = problems(project)
    for path in re.findall(r"relativePath = \"?(.*?)\"?;", project):
        if not (ROOT / "App" / path / "Package.swift").exists():
            found.append(f"There is no package at {path}")
    manifests = {path.parent.name: path.read_text() for path in sorted(ROOT.glob("Packages/*/Package.swift"))}
    code = [path.read_text() for path in sorted((ROOT / "App/Sources").rglob("*.swift"))]
    found += [f"The app imports {name} and doesn't link it" for name in not_linked(project, manifests, code)]
    tracked = subprocess.run(["git", "ls-files", "*.xcconfig", "*.pbxproj"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
    found += personal({path: (ROOT / path).read_text() for path in tracked if path and (ROOT / path).exists()})
    for one in found:
        print(f"{PROJECT}: {one}")
    print(f"The Xcode project: {len(found)} problems")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
