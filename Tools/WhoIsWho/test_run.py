#!/usr/bin/env python3
"""Run with: python3 Tools/WhoIsWho/test_run.py"""
import unittest

from run import ANSWERS, Answers, compare, tidy

# As Project Gutenberg gives a novel.
FILE = """\ufeffThe Project Gutenberg eBook of The Lamp House

Title: The Lamp House

*** START OF THE PROJECT GUTENBERG EBOOK THE LAMP HOUSE ***

Contents

CHAPTER I.

CHAPTER II.

VOLUME I

CHAPTER I.

Mara Voss kept
the _lamps_ at Larkhouse--nobody knew
since when.

[Illustration: Mara
with a lamp]

“Chapter one is the best,” said Tobin.

CHAPTER II. In which it rains

Part I liked best was the rain.

*** END OF THE PROJECT GUTENBERG EBOOK THE LAMP HOUSE ***

Donations
""".replace("\n", "\r\n")

NOVEL = """
Mara: Mara, Mara Voss, Miss Voss
Ann: Ann Voss, Miss Voss
Tobin: Tobin, Tobin Hale, Mr. Hale, Toby
old Hale: Mr. Hale
nobody: Larkhouse
siblings: Mara, Ann
parent: old Hale, Tobin
"""


def cards(*names):
    return [{"label": one[0], "kind": "person", "names": list(one), "mentions": 1} for one in names]


class Run(unittest.TestCase):
    def test_a_file_as_it_comes(self):
        self.assertEqual(tidy(FILE), "# CHAPTER I.\n\nMara Voss kept the lamps at Larkhouse—nobody knew since when.\n\n“Chapter one is the best,” said Tobin.\n\n"
                                     "# CHAPTER II. In which it rains\n\nPart I liked best was the rain.\n")
        fixture = "# Chapter I\n\nOne.\n\nTwo.\n"
        self.assertEqual(tidy(fixture), fixture)
        with self.assertRaises(SystemExit):
            tidy("Only words.\n")

    def test_right_and_wrong(self):
        found = {
            "cards": cards(["Mara Voss", "Mara"], ["Miss Voss"], ["Ann Voss"], ["Tobin"], ["Mr. Hale"], ["Larkhouse"], ["Ilse"], ["Toby"], ["Ann Voss", "Tobin Hale"]),
            "questions": [[1, 0, 2], [4, 3], [3, 0], [5, 3], [6, 3]],
            "family": [
                {"relation": "siblings", "one": 0, "two": 2, "words": []}, {"relation": "married", "one": 0, "two": 2, "words": []},
                {"relation": "parent", "one": 4, "two": 3, "words": []}, {"relation": "parent", "one": 3, "two": 4, "words": []}, {"relation": "married", "one": 6, "two": 3, "words": []},
            ],
        }
        lines = compare(Answers(NOVEL), found)
        self.assertEqual({kind: len(all_of_it) for kind, all_of_it in lines.items()}, {
            "right": 2, "wrong": 2, "can't be told": 1, "family right": 2, "family wrong": 2, "family can't be told": 1, "missed": 1, "two people on one card": 1, "not in the answers": 1,
        })
        self.assertEqual(lines["wrong"], ["Is Tobin Mara Voss?", "Is Larkhouse Tobin?"])
        self.assertEqual(lines["missed"], ["Tobin: Tobin / Toby"])

    def test_answers_that_say_nothing_are_an_error(self):
        for text in ["Mara", "Mara:", "Mara: Mara\nmarried: Mara, Tobin", "Mara: Mara\nMara: Miss Voss"]:
            with self.assertRaises(SystemExit):
                Answers(text)
        for file in ANSWERS.glob("*.txt"):
            self.assertTrue(Answers(file.read_text()).family, file.name)


if __name__ == "__main__":
    unittest.main()
