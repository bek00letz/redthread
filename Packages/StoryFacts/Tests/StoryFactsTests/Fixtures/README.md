# Practice texts for facts

Everything here was invented for these tests. No real people or places are meant.

- **`first-story.txt`** is the one the reading was built on.
- **`second-story.txt`** was written and marked before any reading code, kept aside, and scored once the method was settled.
- **`single-sentences.txt`** holds short passages meant to trick the reading.

All three, with their marks, were written by the agent that wrote the code. No one else has checked them.

## Marks

A line starting with `#` opens a chapter. A paragraph starting with `> ` is a letter. Below the line `===`:

| Line | Means |
|---|---|
| `person: runa = Runa Teck / Runa` | A person and their names, for the memory. `place:` is the same for a place. |
| `fact: runa \| looks \| green eyes \| told` | The book says this. Whose, which kind, the words, and how it is said. The words mean the first place they are written. |
| `maybe:` | Right if found, not counted as missed. Another kind for the same words, or something small. |
| `pair: green eyes \| brown eyes` | A planted contradiction. |
| `fine: red hair \| dyed her hair black` | Only looks like one. |
| `nothing: kitchen = look` | The book has nothing about this. |

How it is said is `told` by the story, `said by runa`, `said` by nobody in particular, or `open`: a reader can't be sure whose it is, or how it is meant, so a question is the right result.

Anything shown as found where there is no mark counts as wrong. In the single sentences, `none: Mara | cat` means that no plain fact about Mara may hold that word.
