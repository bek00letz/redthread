#!/usr/bin/env python3
"""Run with: python3 Tools/PackageChecks/test_one_place.py"""
import unittest

from one_place import RULES, problems

RIGHT = {
    RULES[0][2]: "send(.sayYes(book: book, service, words: words))",
    RULES[1][2]: "let session = URLSession(configuration: .ephemeral)",
    RULES[2][2]: "SecItemAdd(new, nil)\nactor KeychainKeys {}",
    RULES[3][2]: "let keys = KeychainKeys(owner: id)",
}


class OnePlace(unittest.TestCase):
    def test_what_is_in_its_place_is_fine(self):
        self.assertEqual(problems(RIGHT), [])

    def test_anywhere_else_it_is_found(self):
        for line in [
            "helper.send(.sayYes(book: id, service, words: 9))", "let request = OnlineRequest.sayYes", ".readOn(book: id, address, words: 9)",
            "URLSession.shared.data(from: url)", "import Network", "let page = try Data(contentsOf: URL(string: page)!)",
            "SecItemCopyMatching(query, &found)", "let keys = KeychainKeys(owner: id)",
        ]:
            for path in ["App/Sources/Other.swift", "Packages/A/Sources/A/A.swift", "App/OnlineHelper/main.swift"]:
                self.assertEqual([(found, number) for found, number, _ in problems(RIGHT | {path: "import AppKit\n" + line})], [(path, 2)], line)

    def test_comments_and_tests_are_left_alone(self):
        self.assertEqual(problems(RIGHT | {"App/Sources/A.swift": "// .sayYes(", "Packages/A/Tests/ATests/A.swift": "send(.sayYes(book: id))"}), [])

    def test_a_place_that_is_gone_is_said(self):
        for what, _, place, _ in RULES:
            found = problems({path: text for path, text in RIGHT.items() if path != place})
            self.assertTrue(any(path == place and what in said for path, _, said in found), place)


if __name__ == "__main__":
    unittest.main()
