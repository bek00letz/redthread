# Test texts

Text here is either in the public domain or invented for these tests. Nothing comes from a real manuscript in progress.

| File | Source | Why it may be used |
|---|---|---|
| `pride-and-prejudice.txt` | Jane Austen, 1813. Taken from [Project Gutenberg eBook 1342](https://www.gutenberg.org/ebooks/1342), which follows the 1894 George Allen edition. | Published 1813; the author died in 1817. Public domain in the United States, and wherever copyright ends a set time after the author's death. |
| `names/pride-and-prejudice-chapter-3.txt` | Most of chapter III of the file above. | As above. |
| `names/dracula-chapter-1.txt` | Bram Stoker, *Dracula*, 1897, opening of chapter I. From [eBook 345](https://www.gutenberg.org/ebooks/345). | Published 1897; the author died in 1912. |
| `names/treasure-island-chapter-7.txt` | Robert Louis Stevenson, *Treasure Island*, 1883, most of chapter VII. From [eBook 120](https://www.gutenberg.org/ebooks/120). | Published 1883; the author died in 1894. |
| `names/two-alphabets.txt` | Invented for these tests. | Every person, place and event is made up. |

**What was changed.** The Project Gutenberg header, licence, notes and name were removed, as its licence asks when the text is used on its own. The preface, illustrations and captions of the 1894 edition were left out. Lines were joined into paragraphs, italics markers dropped, and double hyphens turned into dashes. The words are untouched, so the texts keep the language of their time.

**Layout.** One paragraph per line, with an empty line between. In the novel, a line starting with `#` opens a chapter.

## Marked names

The files in `names/` have every person and place marked by hand: `{p:id|text}` for a person, `{l:id|text}` for a place. The same ID means the same person or place.

- **Marked:** every proper name of a person, with its title if it has one ("Mr. Bingley", "Count Dracula"), including nicknames, signatures and names in another alphabet. Every named place, building, street, inn, river and mountain.
- **Not marked:** titles alone ("the squire", "the Count"), initials, peoples and nationalities, ships, institutions that are not places, months, compass points, and words in another language.
- A possessive ending is left outside the mark.

`accuracy.json` holds the results measured against these files. It is a record, not a target: the test fails when the numbers change, so that a change is always seen and explained. "Confused" counts a name that was found but filed under someone else, such as "Mr. Bingley" under his sister.
