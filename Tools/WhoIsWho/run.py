#!/usr/bin/env python3
"""Lets the app read a whole novel and compares who it thinks is who with the right answers.

    Tools/WhoIsWho/run.py sense-and-sensibility.txt

The text can be a file as Project Gutenberg gives it, or one of Engine/Fixtures. The answers come from the file in answers/
that has the novel's title. They are written from knowledge of the novel, before anybody has seen what the app says of it.
Only the rules are measured, without a model. Nothing leaves the Mac, and the novel is not kept.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
from itertools import combinations
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ANSWERS = Path(__file__).resolve().parent / "answers"
BUILD = Path(os.environ.get("PACKAGE_BUILD", ROOT / ".build/packages"))
RELATIONS = ("married", "parent", "siblings")
NUMBER = "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|first|second|third|fourth|fifth|last"
CHAPTER = re.compile(rf"(?:chapter|letter|volume|book)\s+(?:the\s+)?(?:[ivxlc]+|\d+|{NUMBER})\b.{{0,60}}", re.I)


def tidy(text):
    """One paragraph per line, and a # in front of a chapter, whatever the file looked like."""
    text = text.removeprefix("\ufeff").replace("\r\n", "\n")
    # What Project Gutenberg puts around a book is no part of it.
    if start := re.search(r"^\*\*\* ?START OF.*$", text, re.M):
        text = text[start.end():]
    if end := re.search(r"^\*\*\* ?END OF.*$|^End of (?:the )?Project Gutenberg.*$", text, re.M):
        text = text[:end.start()]
    text = re.sub(r"\[Illustration[^\]]*\]", "", text)
    chapters, now = [], None
    for part in re.split(r"\n\s*\n", text):
        line = " ".join(part.split())
        heading = line.startswith("# ") or CHAPTER.fullmatch(line) and "\n" not in part.strip()
        if heading:
            now = [line.removeprefix("# ")]
            chapters.append(now)
        elif line and now is not None:
            now.append(line.replace("_", "").replace("--", "—"))
    # In a table of contents nothing follows a chapter.
    chapters = [chapter for chapter in chapters if len(chapter) > 1]
    if not chapters:
        raise SystemExit("No chapters found. Put a line such as “# Chapter 1” before each, with an empty line around it.")
    return "\n\n".join("\n\n".join([f"# {chapter[0]}", *chapter[1:]]) for chapter in chapters) + "\n"


def plain(name):
    return re.sub(r"\W+", " ", name.replace("’", "'")).strip().lower()


class Answers:
    def __init__(self, text):
        self.people, self.nobody, self.family = {}, set(), {}
        for number, line in enumerate(text.splitlines(), 1):
            if not line.strip() or line.startswith("#"):
                continue
            key, colon, rest = line.partition(":")
            names = [name.strip() for name in rest.split(",") if name.strip()]
            if not colon or not names:
                raise SystemExit(f"Line {number} of the answers says nothing: {line}")
            if key == "nobody":
                self.nobody |= set(map(plain, names))
            elif key in RELATIONS:
                if unknown := [name for name in names if name not in self.people]:
                    raise SystemExit(f"Line {number} of the answers is about somebody who isn't there: {', '.join(unknown)}")
                for pair in [(names[0], other) for other in names[1:]] if key == "parent" else combinations(names, 2):
                    self.family[frozenset(pair)] = (key, pair[0])
            elif key in self.people:
                raise SystemExit(f"Line {number} of the answers has {key} a second time")
            else:
                self.people[key] = set(map(plain, names))

    def called(self, name):
        """Who is called that. None when the answers don't know the name."""
        found = {person for person, names in self.people.items() if plain(name) in names}
        return found or (set() if plain(name) in self.nobody else None)

    def fits(self, relation, one, two):
        """Whether the first is that to the second. None where the answers have nothing to say about it."""
        kin = self.family.get(frozenset((one, two)))
        if relation in RELATIONS:
            return bool(kin) and kin[0] == relation and (relation != "parent" or kin[1] == one)
        if relation == "engaged":
            # Said of the end of the book, when they may be married.
            return True if kin and kin[0] == "married" else None
        if relation == "family":
            # "Uncle" and "cousin" are for those who have a relative in between.
            return False if kin else True if self.is_near(one, two) else None
        return None

    def is_near(self, one, two, steps=4):
        near = {one}
        for _ in range(steps):
            near |= {other for pair in self.family if pair & near for other in pair}
        return two in near

    def on(self, card):
        """Whom a card is about, and whether it holds two people by mistake. None when no name is known."""
        known = [who for name in card["names"] if (who := self.called(name)) is not None]
        if not known:
            return None, False
        shared = set.intersection(*known)
        somebody = [who for who in known if who]
        if shared or not somebody:
            return shared, False
        shared = set.intersection(*somebody)
        return (shared, False) if shared else (set.union(*somebody), True)


def judge(answers, who, tie):
    """Whether a tie between two cards is right. None if that can't be told. `who` is whom each card is about."""
    (one, one_is_mixed), (two, two_is_mixed) = who[tie["one"]], who[tie["two"]]
    if one is None or two is None:
        return None
    if one_is_mixed or two_is_mixed:
        return False
    fits = [answers.fits(tie["relation"], a, b) for a in one for b in two if a != b]
    return True if True in fits else None if None in fits else False


def read(novel, *model):
    """What the app finds in a novel, with the rules alone or with a model as well."""
    package = ["--package-path", str(ROOT / "Packages/StoryReading"), "--scratch-path", str(BUILD)]
    with tempfile.TemporaryDirectory() as folder:
        place = Path(folder, "novel.txt")
        place.write_text(novel, encoding="utf-8")
        subprocess.run(["nice", "swift", "build", *package, "-j", "2", "--product", "TryReading"], check=True, stdout=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
        done = subprocess.run(["nice", "swift", "run", "--skip-build", *package, "TryReading", "people", str(place), *model], check=True, stdout=subprocess.PIPE, stdin=subprocess.DEVNULL)
    return json.loads(done.stdout)


def compare(answers, found):
    """What is right, wrong, missed and unknown, as lines to read."""
    cards, who = found["cards"], [answers.on(card) for card in found["cards"]]
    lines = {kind: [] for kind in ["right", "wrong", "can't be told", "family right", "family wrong", "family can't be told", "missed", "two people on one card", "not in the answers"]}

    def name(index):
        return cards[index]["label"]

    def may_be_one(one, two):
        """By the names on both cards as they are now. A card with two people on it is right about neither."""
        return bool(who[one][0] and who[two][0] and who[one][0] & who[two][0]) and not who[one][1] and not who[two][1]

    # Cards that are one once the author has answered what is asked.
    group = list(range(len(cards)))
    for one, *options in found["questions"]:
        text = f"Is {name(one)} {' or '.join(map(name, options))}?"
        if fitting := [other for other in options if may_be_one(one, other)]:
            lines["right"].append(text)
            if len(fitting) == 1:
                group = [group[one] if at == group[fitting[0]] else at for at in group]
        elif None in [who[card][0] for card in [one, *options]]:
            lines["can't be told"].append(text)
        else:
            lines["wrong"].append(text)
    for tie in found["family"]:
        text = f"{name(tie['one'])} and {name(tie['two'])}, {tie['relation']}: {' + '.join(tie['words'])}"
        lines[{True: "family right", False: "family wrong", None: "family can't be told"}[judge(answers, who, tie)]].append(text)
    for person in answers.people:
        # Only where there is no doubt who it is.
        parts = {}
        for index, (people, is_mixed) in enumerate(who):
            if people == {person} and not is_mixed:
                parts.setdefault(group[index], []).append(name(index))
        if len(parts) > 1:
            lines["missed"].append(f"{person}: " + " / ".join(", ".join(part) for part in parts.values()))
    for card, (people, is_mixed) in zip(cards, who):
        if is_mixed:
            lines["two people on one card"].append(f"{card['label']}: {', '.join(card['names'])}")
        elif people is None and card["kind"] != "place":
            lines["not in the answers"].append(f"{card['label']} ({card['mentions']})")
    return lines


def answers_for(file, text):
    """By the name of the file or the title near its beginning."""
    head = plain(text[:5000])
    known = sorted(ANSWERS.glob("*.txt"))
    fitting = [one for one in known if one.stem == file.stem] or [one for one in known if plain(one.stem) in head]
    if len(fitting) != 1:
        raise SystemExit(f"No answers for {file.name}. There are some for: {', '.join(one.stem for one in known)}. Name the file like one of them.")
    return fitting[0]


def main(file):
    text = file.read_text(encoding="utf-8")
    source = answers_for(file, text)
    answers, novel = Answers(source.read_text()), tidy(text)
    print(f"{source.stem}: {len(novel.split()):,} words in {len(re.findall('^# ', novel, re.M))} chapters", flush=True)
    found = read(novel)
    lines = compare(answers, found)
    for kind, all_of_it in lines.items():
        if all_of_it:
            print(f"\n{kind.capitalize()} ({len(all_of_it)})")
            print("\n".join(f"  {line}" for line in all_of_it))
    unclear = len(lines["can't be told"]) + len(lines["family can't be told"])
    print(f"\n{len(found['cards'])} cards. Who is who: {len(lines['right'])} right, {len(lines['wrong'])} wrong, {len(lines['missed'])} people still on two cards or more. "
          f"Family: {len(lines['family right'])} right, {len(lines['family wrong'])} wrong. "
          f"{unclear} can't be told.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(Path(sys.argv[1]))
