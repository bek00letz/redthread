#!/usr/bin/env python3
"""Run with: python3 Tools/PackageChecks/test_xcode_project.py"""
import unittest

from xcode_project import PROJECT, ROOT, not_linked, personal, problems

GOOD = (ROOT / PROJECT).read_text()
ASK, PAGES = "F10000000000000000000071 /* AskMe */", "F10000000000000000000074 /* PrintedPages */"


class XcodeProject(unittest.TestCase):
    def test_ours_is_whole(self):
        self.assertEqual(problems(GOOD), [])

    def test_one_id_for_two_things_is_found(self):
        self.assertIn(ASK, GOOD)
        self.assertIn(PAGES, GOOD)
        found = problems(GOOD.replace("F10000000000000000000074", "F10000000000000000000071"))
        self.assertTrue(any("is there 2 times" in one for one in found), found)
        self.assertTrue(any("AskMe, PrintedPages" in one for one in found), found)

    def test_what_a_merge_lost_is_found(self):
        listed = f"\t\t\t\t{ASK},\n"
        self.assertEqual(GOOD.count(listed), 1)
        self.assertEqual(len(problems(GOOD.replace(listed, ""))), 1)
        self.assertTrue(problems(GOOD.replace(listed, listed * 2)))
        linked = "\t\t\t\tF10000000000000000000070 /* AskMe in Frameworks */,\n"
        self.assertEqual(GOOD.count(linked), 1)
        self.assertEqual(len(problems(GOOD.replace(linked, ""))), 1)
        there = GOOD.index(f"\t\t{ASK} = {{")
        gone = GOOD[:there] + GOOD[GOOD.index("\t\t};\n", there) + len("\t\t};\n"):]
        self.assertIn("F10000000000000000000071 is named and isn't there", problems(gone))

    def test_an_import_without_its_product_is_found(self):
        manifests = {
            "Both": 'products: [.library(name: "Both", targets: ["One", "Two"]), .library(name: "Other", targets: ["Three"])], .package(path: "../Base")',
            "Base": 'products: [.library(name: "Base", targets: ["Four"])]',
        }
        project = "\t\t\tproductName = Both;\n\t\t};\n"
        self.assertEqual(not_linked(project, manifests, ["import AppKit\nimport One\n@testable import Two\nimport Four\n"]), [])
        self.assertEqual(not_linked(project, manifests, ["import Three\n"]), ["Three"])

    def test_a_certificate_in_the_repository_is_found(self):
        self.assertEqual(personal({"a.xcconfig": "// DEVELOPMENT_TEAM = its team\nCODE_SIGN_IDENTITY = -\nDEVELOPMENT_TEAM =\n", PROJECT: GOOD}), [])
        for line in ("CODE_SIGN_IDENTITY = Some One", "CODE_SIGN_IDENTITY[sdk=macosx*] = Some One", '\t\t\t\tDEVELOPMENT_TEAM = ABC;', '\t"CODE_SIGN_IDENTITY[sdk=macosx*]" = "Some One";', "DevelopmentTeam = ABC;"):
            self.assertEqual(len(personal({"a": line})), 1, line)
        self.assertEqual(len(personal({"Config/Signing.xcconfig": "DEVELOPMENT_TEAM = ABC"})), 1)


if __name__ == "__main__":
    unittest.main()
