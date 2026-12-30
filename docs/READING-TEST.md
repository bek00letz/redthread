# Reading test: Apple's on-device model

Run on 30 December 2026 on a Mac with an M1 Pro and 16 GB, macOS 27.2.1, using `Tools/ReadingTest`. Same marked passages as the engine. "Right one" means the name was found and filed under the right person or place.

| Passage | People marked | Model, right one | Engine, right one | Places marked | Model, right one | Engine, found |
|---|--:|--:|--:|--:|--:|--:|
| *Pride and Prejudice* ch. III | 44 | 40 | 33 | 9 | 7 | 0 |
| *Dracula*, opening | 7 | 6 | 3 | 31 | 23 | 0 |
| *Treasure Island* ch. VII | 32 | 22 | 16 | 14 | 11 | 0 |
| Invented, two alphabets | 30 | 16 | 18 | 11 | 7 | 3 |
| **All** | **113** | **84** | **70** | **65** | **48** | **3** |

## What it means

- **Places are the clear gain.** The engine alone finds almost none.
- **People are not settled.** The three novels are famous, and the model may partly remember them. On the only text it cannot have seen, it did no better than the engine.
- **It can go badly wrong at the start.** In the first piece of the invented text it filed five other people under Ilinca. The same name in two alphabets was not linked.
- **Many misses are ones plain search can fix.** It often lists a full name and skips the short form, or finds a name in one piece and not the next.
- **It repeats names from the list it is given** even when they are not in the passage. Checking every name against the text removes these.
- Nationalities and a month were sometimes listed as people, despite instructions.

## What follows

1. The model proposes names. Plain search finds every place they appear. The engine is a second opinion.
2. Putting two names under one person is never settled by the model alone. Clear cases are shown as found, the rest are asked.
3. Say "I found these people" and let the author correct it. Never present it as certain.

## Limits

- One run, four short passages, marked by a single AI agent and not checked by a person, and the two scoring programs differ slightly in how they match identities.
- About 6 seconds of model time per 260 words while the Mac was busy. A whole novel would take most of an hour, so it reads in the background and only rereads changed scenes.
- The system refuses requests when memory is critically low, while still reporting the model as available. After one such episode it kept refusing until the Mac was restarted. Reading must be able to wait.
- Officially supported here: English and French. Not Romanian, Russian or Ukrainian.

## No further round

Decided with the author: comparing more models would not change the design. A stronger model means fewer questions for the author, never none. The passages stay as a check for when the combined method is built.
