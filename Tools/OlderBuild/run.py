#!/usr/bin/env python3
"""Lets the builds that people have work on books written by this one, and the other way round.

    run.py              every build in builds.txt
    run.py <commit>     only this one

The older build's own code for files and for reading is taken from git and compiled with main.swift. The tests in `OlderBuildTests` then take
turns with it on the same files. Nothing is installed, no window opens, and no book of anybody's is touched.
"""
import io
import os
import subprocess
import sys
import tarfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILD = Path(os.environ.get("PACKAGE_BUILD", ROOT / ".build/packages"))
CORE = "Packages/ProjectCore"
READING = "Packages/StoryReading"
JOBS = [] if "GITHUB_ACTIONS" in os.environ else ["-j", "2"]


def builds():
    lines = (line.split("#")[0].split() for line in (HERE / "builds.txt").read_text().splitlines())
    return [words[0] for words in lines if words]


def git(*arguments):
    return subprocess.run(["git", "-C", str(ROOT), *arguments], check=True, stdout=subprocess.PIPE).stdout


def commit(name):
    """Its full name. GitHub's copy has only the newest commit, so an older one is fetched by its full name."""
    try:
        return git("rev-parse", "--verify", "--quiet", f"{name}^{{commit}}").decode().strip()
    except subprocess.CalledProcessError:
        git("fetch", "--quiet", "--depth", "1", "origin", name)
        return name


def tool(name):
    """Compiles the older file code with main.swift, and says where the program is."""
    full = commit(name)
    folder = ROOT / ".build/older" / full
    package = folder / READING
    if not package.exists():
        folder.mkdir(parents=True, exist_ok=True)
        with tarfile.open(fileobj=io.BytesIO(git("archive", full, "Packages"))) as archive:
            archive.extractall(folder, filter="data")
        with open(package / "Package.swift", "a") as manifest:
            manifest.write('\npackage.targets.append(.executableTarget(name: "OlderBuild", dependencies: ["StoryReading", core, session]))\n')
    source = package / "Sources/OlderBuild/main.swift"
    source.parent.mkdir(exist_ok=True)
    text = (HERE / "main.swift").read_text()
    if not source.exists() or source.read_text() != text:
        source.write_text(text)
    build = ["swift", "build", "--package-path", str(package), "--scratch-path", str(folder / "build"), "--product", "OlderBuild", *JOBS]
    subprocess.run(build, check=True, stdin=subprocess.DEVNULL)
    where = subprocess.run([*build, "--show-bin-path"], check=True, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE).stdout
    return Path(where.decode().strip()) / "OlderBuild"


def main(names):
    failed = False
    for name in names:
        print(f"== {name}", flush=True)
        environment = {**os.environ, "OLDER_BUILD": str(tool(name))}
        test = ["swift", "test", "--package-path", CORE, "--scratch-path", str(BUILD), "--filter", "OlderBuildTests", *JOBS]
        failed = subprocess.run(test, cwd=ROOT, env=environment, stdin=subprocess.DEVNULL).returncode != 0 or failed
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or builds()))
