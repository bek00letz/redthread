"""Checks that LibreOffice finds every paragraph of the exported samples, in order."""
import json
import pathlib
import sys
import unicodedata


def letters(text):
    # Programs differ in how they show spaces, breaks and signs. Letters and digits must all be there.
    return "".join(c for c in unicodedata.normalize("NFC", text) if c.isalpha() or c.isnumeric())


samples, read = map(pathlib.Path, sys.argv[1:3])
failures = count = 0
for expected in sorted(samples.glob("*.json")):
    count += 1
    found = letters((read / (expected.stem + ".txt")).read_text("utf-8-sig"))
    position = 0
    for line in json.loads(expected.read_text("utf-8")):
        wanted = letters(line)
        place = found.find(wanted, position)
        if place < 0:
            print(f"{expected.stem}: missing or out of place: {line!r}")
            failures += 1
            break
        position = place + len(wanted)
print(f"{count} files read by LibreOffice, {failures} with something missing.")
sys.exit(1 if failures or not count else 0)
