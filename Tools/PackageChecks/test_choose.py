#!/usr/bin/env python3
"""Run with: python3 Tools/PackageChecks/test_choose.py"""
import re
import tempfile
import unittest
from pathlib import Path

import choose
import run

# Middle uses Base, Top uses Middle, and Lone uses nobody.
USES = {
    "Packages/Base": set(), "Packages/Lone": set(), "Packages/Middle": {"Packages/Base"}, "Packages/Top": {"Packages/Middle"},
    "Packages/ProjectSession": {"Packages/Base"}, "Packages/Client": set(), choose.SERVICE: {"Packages/Client"},
}
ALL = [folder for folder in choose.in_order(USES) if folder != "Packages/ProjectSession"]


class Choosing(unittest.TestCase):
    def check(self, changed, packages, engine=False):
        found, its_engine = choose.affected(USES, changed)
        self.assertEqual(found, [f"Packages/{name}" if "/" not in name else name for name in packages])
        self.assertEqual(its_engine, engine)

    def test_a_change_reaches_everyone_who_uses_it(self):
        self.check(["Packages/Base/Sources/Base/A.swift"], ["Base", "Middle", "Top"])
        self.check(["Packages/Middle/Package.swift"], ["Middle", "Top"])
        self.check(["Packages/Top/Sources/Top/A.swift", "Packages/Lone/Sources/Lone/A.swift"], ["Lone", "Top"])

    def test_tests_are_nobody_elses(self):
        self.check(["Packages/Base/Tests/BaseTests/A.swift"], ["Base"])
        self.check(["Packages/Base/Tests/A.swift", "Packages/Base/Sources/A.swift"], ["Base", "Middle", "Top"])

    def test_through_a_package_that_is_tested_with_the_app(self):
        uses = {**USES, "Packages/Word": {"Packages/ProjectSession"}}
        self.assertEqual(choose.affected(uses, ["Packages/ProjectSession/Sources/A.swift"]), (["Packages/Word"], False))

    def test_a_name_that_only_begins_the_same(self):
        self.check(["Packages/TopHat/Sources/A.swift"], ALL, engine=True)

    def test_the_engine(self):
        self.check(["Packages/Client/Sources/A.swift"], ["Client", choose.SERVICE])
        for path in ["Engine/Service/Sources/A.swift", "Engine/draftline/wails/bridge/a.go", "Config/Product.xcconfig", "THIRD-PARTY-NOTICES.md"]:
            self.check([path], [choose.SERVICE], engine=True)

    def test_what_everyone_may_read(self):
        for path in [
            ".github/workflows/packages.yml", "Tools/PackageChecks/run.py", "Engine/Fixtures/pride-and-prejudice.txt",
            "Fixtures/Stories/a.txt", "Something/new.txt",
        ]:
            self.check([path], ALL, engine=True)

    def test_what_no_package_reads(self):
        self.check(["App/Sources/A.swift", "docs/APP.md", "README.md", "Config/Other.xcconfig", ".github/workflows/app.yml", "Tools/Other/main.swift"], [])
        self.check([], [])

    def test_older_builds_take_turns_with_one_package(self):
        uses = {"Packages/ProjectCore": set(), "Packages/Other": {"Packages/ProjectCore"}}
        self.assertEqual(choose.affected(uses, ["Tools/OlderBuild/builds.txt"]), (["Packages/ProjectCore"], False))

    def test_used_ones_come_first(self):
        order = choose.in_order(USES)
        for folder, uses in USES.items():
            self.assertTrue(all(order.index(other) < order.index(folder) for other in uses))
        self.assertEqual(order[-1], choose.SERVICE)


class Reading(unittest.TestCase):
    def read(self, dependencies):
        with tempfile.TemporaryDirectory() as folder:
            for name, text in {"One": "", "Two": dependencies}.items():
                package = Path(folder, "Packages", name)
                package.mkdir(parents=True)
                (package / "Package.swift").write_text(text)
            return choose.manifests(Path(folder))

    def test_dependencies(self):
        for text in ['.package(path: "../One")', '.package(name: "One", path: "../One"),', '// .package(what)\n.package(\n  path: "../One"\n)']:
            self.assertEqual(self.read(text)["Packages/Two"], {"Packages/One"})
        self.assertEqual(self.read('.package(url: "https://example.com/a", from: "1.0.0")')["Packages/Two"], set())

    def test_what_it_cannot_read_is_an_error(self):
        for text in [".package(path: one)", '.package(path: "../Gone")']:
            with self.assertRaises(SystemExit):
                self.read(text)

    def app_paths(self):
        return (choose.ROOT / ".github/workflows/app.yml").read_text().split("workflow_dispatch")[0]

    def test_this_repository(self):
        uses = choose.manifests(choose.ROOT)
        self.assertLessEqual(choose.WITH_THE_APP, uses.keys())
        self.assertIn("Packages/ProjectCore", uses["Packages/ProjectSession"])
        self.assertIn("Packages/EngineClient", uses[choose.SERVICE])
        # The page reads the clipboard with the package for Word files. The page is tested with the app.
        self.assertIn("Packages/WordFiles", uses["Packages/ProjectEditor"])
        for package in choose.WITH_THE_APP:
            for used in [package, *uses[package]]:
                # A star stands for any one folder, as GitHub reads it.
                named = rf'"(?:{re.escape(used)}|Packages/\*)/(\*\*|Sources/\*\*)"'
                self.assertRegex(self.app_paths(), named, f"app.yml has to run for {used}")
        # What run.py knows about single packages is about packages that are here.
        self.assertLessEqual(run.SPECIAL.keys() | run.SCORES.keys(), uses.keys())


if __name__ == "__main__":
    unittest.main()
