#!/usr/bin/env python3
"""Tests packages one after another in one build folder, so what they share is compiled once.

    run.py Packages/StoryTime Packages/StoryFacts

Every package runs, also after one that failed. The end says which did what, with the scores they wrote. On GitHub
that goes into the summary of the run.
"""
import os
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BUILD = Path(os.environ.get("PACKAGE_BUILD", ROOT / ".build/packages"))
# A test that hangs must not take the time of the others.
MOST_MINUTES = 15
# With the same options everywhere, optimised code is shared too.
OPTIMISED = ["-c", "release", "-Xswiftc", "-enable-testing"]


def swift(command, folder, *arguments):
    return ["swift", command, "--package-path", folder, "--scratch-path", str(BUILD), *arguments]


def test(folder, *arguments):
    return swift("test", folder, *arguments)


# What a package needs beyond plain tests. One that isn't here just runs its tests.
SPECIAL = {
    "Packages/BoardSurface": lambda folder: [test(folder), swift("run", folder, *OPTIMISED, "MeasureBoard")],
    # The builds people have must be able to go on with the books this one writes.
    "Packages/ProjectCore": lambda folder: [test(folder), ["Tools/OlderBuild/run.py"]],
    "Packages/WordFiles": lambda folder: [
        test(folder, "--skip", "RoundTripTests", "--skip", "LongBookTests"),
        # Optimised, because that is what the measured times are about.
        test(folder, *OPTIMISED, "--filter", "RoundTripTests", "--filter", "LongBookTests"),
    ],
    "Packages/StoryReading": lambda folder: [test(folder), swift("run", folder, *OPTIMISED, "TryReading", "measure")],
    # Go's library and the two services come first. They have folders of their own, so the two builds never mix.
    "Engine/Service": lambda folder: [["Engine/Service/assemble.sh"], test(folder)],
}

# Where each package writes its scores, if it has any.
SCORES = {
    "Packages/BoardSurface": "BOARD_NUMBERS",
    "Packages/IdeaReader": "IDEA_SCORES",
    "Packages/Renaming": "RENAME_SCORES",
    "Packages/StoryFacts": "FACT_SCORES",
    "Packages/StoryMemory": "MEMORY_SCORES",
    "Packages/StoryReading": "READING_NUMBERS",
    "Packages/StoryTime": "TIME_SCORES",
    "Packages/WordFiles": "WORD_MEASURES",
    "Engine/Service": "ENGINE_REPORT",
}


def run(command, environment):
    """None when it went well, otherwise what happened in a few words."""
    print("$", " ".join(command), flush=True)
    process = subprocess.Popen(command, cwd=ROOT, env=environment, start_new_session=True)
    try:
        status = process.wait(MOST_MINUTES * 60)
        return None if status == 0 else f"ended with {status}"
    except subprocess.TimeoutExpired:
        return f"stopped after {MOST_MINUTES} minutes"
    finally:
        # Also what it started and left behind.
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
        process.wait()


def main(folders):
    on_github = "GITHUB_ACTIONS" in os.environ
    rows, scores, failed = [], [], False
    with tempfile.TemporaryDirectory() as reports:
        for folder in folders:
            name = "EngineService" if folder == "Engine/Service" else Path(folder).name
            report = Path(reports, f"{name}.md")
            environment = dict(os.environ)
            if folder in SCORES:
                environment[SCORES[folder]] = str(report)
            print(f"::group::{name}" if on_github else f"\n== {name}", flush=True)
            start, problems = time.monotonic(), []
            for command in SPECIAL.get(folder, lambda folder: [test(folder)])(folder):
                if problem := run(command, environment):
                    problems.append(f"`{' '.join(command[:2])}` {problem}")
                    # Without the service there is nothing to test.
                    if command[0].endswith("assemble.sh"):
                        break
            seconds = round(time.monotonic() - start)
            if on_github:
                print("::endgroup::", flush=True)
                if problems:
                    print(f"::error title={name}::{', '.join(problems)}", flush=True)
            failed = failed or bool(problems)
            rows.append(f"| {name} | {', '.join(problems) or 'Passed'} | {seconds // 60}:{seconds % 60:02} |")
            if report.exists():
                scores.append(f"<details><summary>{name}</summary>\n\n{report.read_text().strip()}\n\n</details>")
    summary = "\n".join(["### Packages", "", "| Package | Result | Time |", "|---|---|--:|", *rows, "", *scores, ""])
    print(summary, flush=True)
    if path := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(path, "a") as file:
            file.write(summary)
    return 1 if failed else 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    sys.exit(main(sys.argv[1:]))
