# Practice stories for time

Both stories were invented for these tests. No real people or places are meant.

- **`first-story.txt`** is the one the rules were developed on.
- **`second-story.txt`** was written before any rule was tried, and is scored only after the code is committed.

Both, with their marks, were written by the agent that wrote the code. No one else has checked them.

## Marks

A line starting with `#` opens a chapter. A paragraph starting with `> ` is a letter.

- `{p:id|words}` names a person.
- `{t:meaning|words}` says something about time. `{t:meaning@place|words}` also says where that is on the timeline. Without `@` the place is not scored. `@?` means a reader cannot tell either.

A meaning is written the way `TimeMeaning.description` writes it:

| Written | Means |
|---|---|
| `1911-04-03 monday`, `1911-04`, `1911 spring`, `1890..1899` | A date, as much of it as the words give |
| `*-05`, `*-04-03`, `monday`, `09:00`, `morning` | A date without its year, a weekday, a time of day |
| `+3 years`, `-1 week`, `+? weeks` | A distance. `?` is an amount the words leave open. |
| `same spring` | "That spring" |
| `age 9 ada`, `at age 9 ada` | "Ada was nine", "when Ada was nine" |

A distance in years leads to a calendar year, one in months to a month, one in weeks to the seven days around it, and one in days to a day.

Below the line `===`, `wrong:` lists the planted mistakes with their passages, and `fine:` what only looks like one. `places:` lists the places by name, for the memory. The two `places:` lines were added later, before the second story was scored. After that score one mark was corrected: "2 June" had been given a year it does not have.

Anything found where there is no mark counts as wrong.
