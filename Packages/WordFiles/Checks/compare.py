"""Checks that LibreOffice finds every paragraph of the exported samples, in order, and every footnote.

Reads LibreOffice's own flat format rather than plain text, where the numbers of notes stand among the words.
"""
import json
import pathlib
import sys
import unicodedata
import xml.etree.ElementTree as ElementTree

TEXT = "{urn:oasis:names:tc:opendocument:xmlns:text:1.0}"
OFFICE = "{urn:oasis:names:tc:opendocument:xmlns:office:1.0}"


def letters(text):
    # Programs differ in how they show spaces, breaks and signs. Letters and digits must all be there.
    return "".join(c for c in unicodedata.normalize("NFC", text) if c.isalpha() or c.isnumeric())


def words(node, notes):
    """The words in a paragraph. Its notes are put aside, without their numbers."""
    result = node.text or ""
    for child in node:
        if child.tag == TEXT + "note":
            body = child.find(TEXT + "note-body")
            notes.append(words(body, notes))
        elif not child.tag.endswith(("}title", "}desc", "}binary-data")):
            result += words(child, notes)
        result += child.tail or ""
    return result


samples, read = map(pathlib.Path, sys.argv[1:3])
failures = count = lines = notes_checked = 0
for path in sorted(samples.glob("*.json")):
    count += 1
    expected = json.loads(path.read_text("utf-8"))
    root = ElementTree.parse(read / (path.stem + ".fodt")).getroot()
    notes = []
    text = letters(words(root.find(f"{OFFICE}body/{OFFICE}text"), notes))
    all_notes = letters(" ".join(notes))
    position, problems = 0, []
    for line in expected["lines"]:
        wanted = letters(line)
        place = text.find(wanted, position)
        if place < 0:
            problems.append(f"missing or out of place: {line!r}")
            break
        position = place + len(wanted)
        lines += 1
    for note in expected["notes"]:
        notes_checked += 1
        if letters(note) not in all_notes:
            problems.append(f"missing or out of place, in a footnote: {note!r}")
    for problem in problems:
        print(f"{path.stem}: {problem}")
    failures += bool(problems)
print(f"{count} files read by LibreOffice, {failures} with something missing. {lines} paragraphs and {notes_checked} parts of footnotes found or looked for.")
sys.exit(1 if failures or not count or not notes_checked else 0)
