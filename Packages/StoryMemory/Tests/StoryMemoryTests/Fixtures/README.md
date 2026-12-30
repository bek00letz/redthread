# Test texts for the memory

Everything here was invented for these tests. No real people or places are meant.

**`second-story.txt`** was written before the code and set aside, to be scored only at the end. Names are marked the way `Engine/Fixtures/README.md` describes: `{p:id|text}` for a person, `{l:id|text}` for a place, and here also `{t:id|text}` for a title used as a name. A line starting with `#` opens a chapter. It has two people who share a first name, two who share a full name, a name that is also a month, one that is also an ordinary word, a street with a person's surname, and a name in two alphabets.

The text, its marks and its answers were written by the agent that also wrote the code. No one else has checked them.

**`recorded-*.json`** holds the raw answers of Apple's on-device model for the two invented stories, recorded once on macOS 27.2 with `swift run -c release RecordAnswers` in `Packages/StoryMemory`. Each answer is kept with the passage it was given for. If the way passages are cut or asked about changes, they must be recorded again.
