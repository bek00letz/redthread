# Test texts for the memory

Everything here was invented for these tests. No real people or places are meant.

**`second-story.txt`** was written before the code and set aside, to be scored only at the end. Names are marked the way `Engine/Fixtures/README.md` describes: `{p:id|text}` for a person, `{l:id|text}` for a place, and here also `{t:id|text}` for a title used as a name. A line starting with `#` opens a chapter. It has two people who share a first name, two who share a full name, a name that is also a month, one that is also an ordinary word, a street with a person's surname, and a name in two alphabets.

The text, its marks and its answers were written by the agent that also wrote the code. No one else has checked them.

**`passages.txt`** holds 49 short invented passages, marked the same way. Each has a line with its name, its set, `dark` or `calm`, and its language. Twelve were `seen` by the model before, 23 are the `first` new set and 14 the `second`. Both new sets were marked before the model read them. `passages-scores.md` is their score with the recorded answers.

**`phrase-passages.txt`** holds 16 short invented passages with names of several words, such as "the Giants of the West", and with words that only look like one. Marked before the rules for them were scored, by the agent that wrote both.

**`recorded-*.json`** holds the answers of Apple's on-device model for the invented stories, the passages, and the four texts in `Engine/Fixtures/names`, as read from its plain lines, recorded on macOS 27.2 with `swift run -c release RecordAnswers` in `Packages/StoryMemory`. Each answer is kept with the passage it was given for. If the way passages are cut or asked about changes, they must be recorded again.

**`third-story.txt` and `third-passages.txt`** were written and marked before there was any finder of names without a model, and kept for one final score, which is in `docs/MEMORY.md`. They have been seen now: for another score write new ones. Here `{o:id|text}` also marks what has a name and is neither a person nor a place: a boat, a dog, a firm. The marks were written by the agent that also wrote the finder. No one else has checked them.
