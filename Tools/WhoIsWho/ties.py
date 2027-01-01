#!/usr/bin/env python3
"""Lets the app read a whole novel and compares who it thinks is what to whom with the right answers.

    Tools/WhoIsWho/ties.py sense-and-sensibility.txt          the rules alone
    Tools/WhoIsWho/ties.py sense-and-sensibility.txt apple    with a model as well, which takes hours

Run by hand only. The texts and the answers are the same as for run.py. The answers say who is married, whose parent and whose
brother or sister. An uncle or a cousin is right if the answers have a relative in between. Of friends, enemies and employers they
say nothing, so those are only counted. A model runs where it always does. Measure one that isn't on this Mac only with a novel
that is nobody's secret.
"""
import re
import sys
from pathlib import Path

from run import Answers, answers_for, judge, read, tidy

VERDICTS = {True: "right", False: "wrong", None: "can't be told"}


def measure(answers, found):
    """What is right, wrong and unknown, apart for what is shown and what is only asked, and what neither of them has."""
    who = [answers.on(card) for card in found["cards"]]
    lines = {f"{how}, {verdict}": [] for how in ("shown", "asked") for verdict in VERDICTS.values()}
    known = set()
    for tie in found["family"]:
        verdict = judge(answers, who, tie)
        name, other = (found["cards"][tie[end]]["label"] for end in ("one", "two"))
        lines[f"{'shown' if tie['isShown'] else 'asked'}, {VERDICTS[verdict]}"].append(f"{name} and {other}, {tie['relation']}: {' + '.join(tie['words'])}")
        if verdict:
            known |= {frozenset((a, b)) for a in who[tie["one"]][0] for b in who[tie["two"]][0] if a != b and answers.fits(tie["relation"], a, b)}
    # Nobody can tie somebody who has no card.
    there = set().union(*(people for people, is_mixed in who if people and not is_mixed))
    lines["missed"] = [f"{' and '.join(sorted(pair))}, {kin}" for pair, (kin, _) in answers.family.items() if pair <= there and pair not in known]
    return lines


def main(file, *model):
    text = file.read_text(encoding="utf-8")
    source = answers_for(file, text)
    answers, novel = Answers(source.read_text()), tidy(text)
    print(f"{source.stem}: {len(novel.split()):,} words in {len(re.findall('^# ', novel, re.M))} chapters, {' '.join(model) or 'the rules alone'}", flush=True)
    lines = measure(answers, read(novel, *model))
    for kind, all_of_it in lines.items():
        if all_of_it:
            print(f"\n{kind.capitalize()} ({len(all_of_it)})")
            print("\n".join(f"  {line}" for line in all_of_it))
    print("\n" + ". ".join(f"{kind.capitalize()}: {len(all_of_it)}" for kind, all_of_it in lines.items()) + ".")


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    main(Path(sys.argv[1]), *sys.argv[2:])
