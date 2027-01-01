# The model connection

How the app connects to a language model. Decided by the author on 31 December 2026. Step 1 of [part 8](#8-order-and-what-is-costly-to-change) is built, and so is step 2 with the rows per job. Of step 3 everything is built that doesn't depend on which model answers. No service was ever asked, the code for the keychain was never run, and the helper never started inside a signed app. Everything about other companies was looked up on their own pages on 31 December 2026, and will change.

**In short**

- One door in the app for every job and every model: Apple's, one that runs on this Mac, or an online one with the author's own key.
- Apple's model stays the default until the author picks another. One choice for everything, and a different one per job where wanted.
- A book goes online only after a yes for that book and that service. It is read when the author says so, not by itself.
- Before the yes the app shows how much text it is, not an amount of money.
- First to build: the door itself with Apple's model behind it, then online models with the author's own key, then family ties for the People board. Models on this Mac come later.

**Decided by the author**

1. **Online reading starts with a button,** not by itself. It keeps sending and cost in sight.
2. **One yes per book and service,** for all jobs.
3. **The app shows the amount of text, not money,** with a link to the prices.
4. **The app may be signed with a certificate** this Mac already has. That happens when a build is installed. Its name is never in the repository.
5. **Online comes before models on this Mac.**

Six pictures go with this, each light and dark: adding a model, the key, the yes, a model for each job, no credit left, and the quick change. They are drawn from real views off screen, with invented words, and kept outside the repository. The views the app has now draw themselves the same way: `Pictures` in the tests of `Packages/ModelPages`.

## 1. The jobs

Plain rules go first. The model gets what they may have missed. Plain search then checks every quote. The author decides.

| Job | Now | Text it needs at once | Answer | How strong a model |
| --- | --- | --- | --- | --- |
| Names, who is who | Built, with Apple's | A few paragraphs | Short list | Small is enough: 84 of 113 people in our test |
| Sorting a short phrase | Built, with Apple's | One phrase | One word from a list | Small |
| **Facts about people and places** | Rules, and a model the author added | A chapter, and who and where is known already | Who, which kind, the words, and who "he" is | Middle. Apple's was poor at listing facts |
| **Ties between people** | Rules, and a model the author added | A chapter, and who is known already | Two people, the tie, a quote | Middle |
| Storylines and places boards | Planned | A chapter, then the short results of all | List with quotes | Middle |
| Ask me something | Rules only | What was found, and one passage | One question, never an answer | Middle |
| Help with wording | Built, [not switched on](#help-with-wording) | The selected words and a little around them | What isn't working, then a few versions | Middle to strong |
| Critique | Planned | A chapter to the whole book | Remarks with quotes | Strong |
| Structure from an idea | Tried, with Apple's | The idea | List | Small to about 300 words, then middle |

- **Ties come first.** In our own trials rules alone found 2 of 48 family ties in one novel. The People board is nearly empty without this.
- **Ties and facts are two questions,** though both need the same chapter, so the text goes once for each. Each is a job with a model of its own. Answers about ties that are paid for would be worth nothing under new instructions. And whether one question with two forms of answer gets worse can only be seen with a real model. What it would save stands [below](#4-cost). Until somebody measures it, a job more is a reading more.
- Names stay apart in any case, because Apple's model does them well and for nothing.
- **What can't be shared:** wording, critique and Ask me something. They start from something the author does.
- Apple's model holds 4,096 tokens, question and answer together, as measured on this Mac without sending it any text. A token is a piece of a word, and this is about 2,500 words or fewer. A chapter often doesn't fit, so there it reads in parts and misses ties that span two of them.

## 2. Connecting

Nothing is asked at first launch. Without a model everything works as today.

**From no model to "it works"**

| | What the author does | What the app does |
| --- | --- | --- |
| Apple's | Nothing | Uses it if it is there. If not, says why in People and places, as today |
| Ollama, LM Studio | Opens that app, picks a model, presses Check | Looks on this Mac while "Add a model" is open, lists the models and says which fit |
| Online | Pastes a key, picks a model | Asks the service for its list of models, tries one |
| Another service | Gives its address, a key, a name | The same |

- **The try-out** uses a page we invented. It checks that names come back, that quotes stand in the text, and how long it took. So "It works" means it works for this job, not only that something answered. For an online model it costs a fraction of a cent.
- **Three steps for whoever has a key:** the service, the key, Add. The one button first says Check, and Return presses it. Only then does the key go anywhere. The field for the key has the keyboard when its page comes in, and again after an error, with the key selected. The app takes the newest model and tries it, so nothing else has to be chosen, and the button says Add. A second model of the same service uses the key that is there.
- **A key at the wrong service** is told before it is sent, where its first letters say whose it is (`Service.owner`). Many services copied the plain `sk-`, so that alone says nothing, and such a key goes where the author said.
- **Cancel while it is added** adds nothing. A key that was there before is there again.
- **The first model added does everything** from then on, as docs/PRODUCT.md says, and nothing is sent before a book has its yes. One that isn't good enough for ties leaves ties and facts to plain rules, unless it is chosen for them by hand. The next models stand ready until they are chosen.
- **Removing a model** never puts another paid one in its place. Its key and every yes for its service go too, unless another model needs them. What couldn't be taken away is said.
- **The key** lives in the Mac's keychain. It is never in the book's file, the settings file, a log or an error message. After it is pasted it can be replaced or removed, not shown.
- **Before keys: a signing certificate.** The app is signed without one today, though this Mac has suitable ones. As far as Apple's notes tell, macOS then takes each new build for a different app, and would ask for permission to read the key after every update. Not tried, because that would have made this Mac ask.

**When something is wrong.** The words stand where the job is, never over the page. What was found stays.

| What happened | What it says | Then |
| --- | --- | --- |
| Wrong key | Anthropic didn't accept the key. It may have been deleted, or a part is missing. | Paste it again |
| No credit | There is no credit left at Anthropic. Add some on their site, then choose Go on. | Open their site, or another model |
| The author's own limit | You reached the limit you set at Anthropic. | Open their site, or another model |
| No network | This Mac is offline. Reading goes on when it is back. | Nothing to do |
| Slow or busy | Anthropic is busy. Trying again in a minute. | Nothing. After three times it stops and says so |
| A refused passage | The model wouldn't read 2 passages. Plain rules read them. | Show them, or try another model |
| Model is gone | Claude Sonnet 5.6 is no longer offered. Pick another to go on. | The list. The app never picks a paid model itself |
| Local app closed | Ollama isn't open. | Open Ollama |
| Local model too weak | This model's answers can't be used for ties. | Another model |

Services say these apart: a wrong key, no credit, too fast, too long and a missing model each have their own answer. Two of them send "too fast" and "no credit" under the same number (429), so the app has to read the reason as well. Anthropic also gives the date on which a model ends, so the app can say so before.

## 3. Consent

**What is asked:** "Send this book to Anthropic?" **When:** the first time the author presses "Read 41 chapters" for this book and service, not when a key is added or a model is chosen. **Once per:** book and service. It holds for all jobs, on this Mac.

- Another service, another book or a copy of the book asks again. Another model of the same service doesn't.
- **A yes is for one file** (`BookFile`), because a copy made in Finder has the project's identity too. The app knows a file again by its drive, the number the drive gave it and when it was made, and notes each time a save of its own puts a new file in its place. So moving and renaming ask nothing. A copy, "Save as", a backup, a file that something else replaced and a whole version that was brought back ask again. On drives that use their numbers again it asks each time the book is opened. Too often is fine, too seldom isn't.
- **If the note of a yes got lost,** the question says so. So it does for a copy.
- Once per job would be five questions about the same text going to the same place. People stop reading those.
- **A job that came after the yes is said, not hidden in it.** The app remembers what each yes was told to be for (`KnownBook.jobs`). One from before that was for names and ties. Where more is asked now, a line stands below the button before it is pressed: "New since you said yes: what the text says about people and places. For that the text goes to Anthropic once more." Pressing the button is then enough, as long as no more goes than the yes still has room for. Otherwise the question comes again and says why.
- **Help with a few words can have a yes of its own.** Whoever asks for it before the book was ever sent is asked about those words alone, and that yes lets nothing else go (`Yes.only`). Whoever said yes to the book is told once that what they select goes there as well. These words come on top of what the yes has room for, so help with a sentence takes nothing from the reading.
- It isn't in the book's file, so nobody else's Mac inherits the yes. docs/FORMAT.md already says so.
- Return doesn't press "Send and read".
- With names at one service and ties at another there are two questions, one after the other, and nothing is sent before both have a yes.
- An idea typed in before there is a book has its own small question.
- **What goes:** the text of chapters, and for ties and facts the names already known. **What doesn't:** notes, pinboard, title, the author's name, the names of files. Notes can be added later, with a question of their own.
- The yes can be taken back at any time. What was sent can't be.

**What was sent** is a list on this Mac: when, which job, which chapters, how many words, to whom, which model. Before the yes, "See what is sent" shows one real request in full. The list keeps no copy of the text and goes nowhere.

- **"Maybe"** stands beside what was under way when the connection broke. Nobody can tell whether it arrived, so it counts. What surely never left, because there was no network or nobody at the address, isn't listed and doesn't count.
- **A list that can't be read** is put aside and kept, and it says so where the list is, for as long as the old file is there.

**"Local" is not always local.** An address on this Mac proves nothing:

- Ollama also offers models that run on its own servers, at the same address. It marks them, so the app can tell. They count as online.
- LM Studio can pass a question on to another of the author's computers. Its list doesn't say so. So everything there counts as online, and the app says why.
- Any other address that isn't this Mac counts as online and asks.

**What services say about text sent with a key**

| Service | Training | Kept | Sure? |
| --- | --- | --- | --- |
| Anthropic: [training](https://privacy.claude.com/en/articles/7996868-is-my-data-used-for-model-training), [keeping](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data) | No, unless allowed or sent as feedback | Up to 30 days. If flagged up to 2 years, and the score of that check up to 7. Some models have their own rule | Yes, pages of July and August 2026 |
| [OpenAI](https://developers.openai.com/api/docs/guides/your-data) | No, unless allowed | Up to 30 days to look for misuse. Answers longer unless told not to, so the app always says not to | Yes |
| [Google, paid](https://aistudio.google.com/docs/terms) | No | [55 days](https://aistudio.google.com/docs/usage-policies) to look for misuse | Yes |
| [Google, unpaid](https://aistudio.google.com/docs/terms) | **Yes, and people may read it.** Not in the European Economic Area, Switzerland and the United Kingdom | Unsure | The rule yes. The app can't see whether a key is paid |
| [Mistral](https://help.mistral.ai/en/articles/455207-can-i-opt-out-of-my-input-or-output-data-being-used-for-training) | **May, unless switched off** in its settings | Not found | Unsure |
| [xAI](https://docs.grok.com/docs/resources/faq-api/security) | No, unless allowed | 30 days | Yes |
| [OpenRouter](https://openrouter.ai/docs/guides/privacy/provider-logging), a middleman | Depends on who answers | Depends on who answers | Yes. The app would ask it, with every question, to use only those that keep nothing |

- The question shows this line for the service, with the date we looked and a link. For "Another service" it says "We don't know what this service does with your text."
- For Google it says first what an unpaid key means, that the app can't see which kind a key is, and where to look: "Plan", beside the project on the page for keys. A button opens that page.

## 4. Cost

**Show the amount of text, not money,** because prices don't hold still: Google's Gemini 3.8 Flash doubles on 1 January 2027, the day after this was written. Anthropic, OpenAI and Google don't give prices in their lists of models, so an amount in the app would be typed in by us, and wrong sooner or later. OpenRouter does give them, and there it can be shown.

The question says how many words go, why that is more than the book has, roughly how many tokens the model reads, that the author pays the service, and links to its price page. Whoever asks a question gives it to be counted exactly as it goes, with our instructions (`questions(for:)`), and three bytes count as one token. English has about four to one, so that is a little too much.

Measured with an invented service, names and ties together, before there were facts:

| | Words in the book | Words sent | Tokens shown |
| --- | --- | --- | --- |
| The invented sample book | about 250 | about 740 | 5,100 |
| A novel in the public domain, cut at 90,000 words | 91,000 | 278,000 | 657,000 |

**Facts are one more reading of the text.** Their instructions are about 730 tokens a chapter, those for ties 470. Worked out for the same novel: 94,000 words and about 210,000 tokens more, so some 870,000 in all. In the sample book, which is nearly all instructions, it is 2,650 more.

**The first real numbers** are from one short chapter, partly in Cyrillic, as the service counted them:

| | Words sent | Tokens | For each word |
| --- | --- | --- | --- |
| Names | 1,351 | 4,563 | 3.4 |
| Ties | 841 | 2,265 | 2.7 |
| Together | 2,192 | 6,828 | 3.1 |

- **2.4 for each word was never a rule,** only what came out for a whole novel. Nothing in the app reckons with it. A short chapter has more instructions for each word, and Cyrillic has two bytes a letter, which the app counts.
- **For ties the estimate holds:** it gives about 2,300 to 2,500 for that many words, and 2,265 were used.
- **For names it was most likely too low.** The short phrases are asked as soon as somebody is found, each with 250 tokens of instructions, and nobody was told of them before. Now they are counted in, one for 200 words where the names are still open (`wordsPerPhrase`). In the novel it was one for 500, so this is a little too much there.
- That is worked out from our own questions. What the author was shown that day isn't known.

**What the novel's tokens are,** in what really went, with an invented model that names ten people. Text and instructions are in thousands of tokens, and "before" is with 260 words at a time:

| | Questions before | now | Words | Text | Instructions before | now |
| --- | --- | --- | --- | --- | --- | --- |
| Names, first question | 493 | 118 | 91,000 | 173 | 150 | 36 |
| Names, second question, about words left out | 434 | 118 | 87,000 | 166 | 104 | 28 |
| Short phrases | 172 | 173 | 900 | 2 | 43 | 43 |
| Ties | 47 | 47 | 93,000 | 176 | 22 | 22 |
| Together | 1,146 | 456 | 272,000 | 517 | 319 | 129 |

- **The text itself is most of it,** and goes up to three times. Passages don't overlap, and a chapter for ties is cut only where the model has no room for all of it. Of 90,000 words some 300 are ours.
- **The second question is an upper limit.** It is only about passages in which the first answer left out something that looks like a name. With a model that named fifty people and places it was 55,000 words instead of 87,000.

**A model with room gets about 1,000 words at once** (`NameAsker.wordsAtOnce`), which is four to six passages of one chapter. That is a quarter less in all. With the invented model as many people and places came out as before, 134.

- Only a model known to have the room, some 17,000 tokens for this. Apple's, and any that doesn't say how much it holds, is asked as before, to the letter.
- Each passage keeps an answer of its own. So a changed paragraph sends its passage and not the chapter, and changing the model loses nothing.
- If the model refuses them together, each is asked about alone, and only the one it won't read is left out.
- If the author pauses between the two questions about names, the first answer is kept until they go on, as long as the app is open.

**Not done, because only a real model can show what it would lose.** With what is measured on public-domain novels, by whoever has the key:

| To measure | What it would save of the novel's 657,000 |
| --- | --- |
| Whether a strong model needs the second question. It is there because Apple's leaves out short forms | up to 195,000 |
| Names and ties in one question. It needs new instructions, and one model for both jobs | about 175,000 |
| Ties and facts in one question. It needs new instructions, and one model for both jobs | about 190,000 of those for facts |
| Many short phrases in one question | about 40,000 |
| A whole chapter at once for names, instead of 1,000 words | about 35,000 |
| Whether 1,000 words find as many names as 260. If not, the number goes down | nothing, it may cost up to 200,000 |

**Not worth it:** leaving out passages in which plain rules found nothing open. Only 22 of the novel's 497 passages have no word that looks like a name. And what the rules can't tell is who is who, so where they are sure of a name there is still something to ask.

Afterwards "What was sent" shows what was really used, which every service reports with its answer.

**So that it's clear what we are talking about**, a novel of 120,000 words, read once for ties and facts, at prices of 31 December 2026:

| | About |
| --- | --- |
| A small model | 5 cents |
| A middle one | 1 dollar |
| A large one | 1.50 to 4.50 dollars |

This is worked out, not measured, and from when ties and facts were to be one question: 200,000 to 260,000 tokens to read and 30,000 to 60,000 to answer. As two it is nearly twice as much to read. Models that think before they answer use more, and we don't know how much. The smallest amount Anthropic sells is 5 dollars.

**What keeps it small**

- Every answer is kept with a fingerprint of its passage. Only changed passages are read again. This is how reading works today.
- Online reading starts with a button: "Read 3 chapters", with the words that would go beside it. A day of rewriting is then one reading, not thirty.
- Anthropic and OpenAI take half the price if an answer may take up to a day. Good for a first reading, later. Anthropic keeps such questions for 29 days.
- Counting tokens at a service would send the text. So the app estimates by itself, a little too high.

## 5. Choosing per job

- **The default** is in Settings, under Models: one choice for everything. Below it one row per job, which says "Same as above" until it is changed.
- **The quick change** is where the job is. People and places says in a quiet line "Names by Apple's model, ties and facts by Claude Sonnet 5.6", with Change beside it. The boards get the same line, and wording and critique have it in their own panel, once a model reads for them. **The line is only there once a model was added.** Whoever never wants one sees nothing new except a page in Settings. It opens a menu: same as everything else, the models already added, no model, Models…
- No new button in the window or toolbar, and nothing on the page.
- The menu says for each model whether it is on this Mac or online. Choosing an online one sends nothing and asks nothing. The button to read comes, and that asks.
- A model that failed the try-out for a job is still there, with "Good for names only" below it. The try-out asks about ties. Who can copy words exactly there is trusted with facts as well, because each of those is checked too.
- A choice holds for all books. Whether a book may be sent is a matter of that book.

## 6. Under it

**One boundary.** It is built, with Apple's model behind it, in `Packages/LanguageModels`. Names, phrases and ideas keep their own doors, and all go through this one below them:

```swift
public protocol LanguageModel: Sendable {
    var card: ModelCard { get }
    func problem(in language: LanguageTag?) -> ModelProblem?
    func answer(_ question: ModelQuestion) async throws -> String
}
```

- A question has the instructions, the text kept apart from them, and the most an answer may take. An answer is plain lines, because Apple's filter refused dark fiction in a strict form and not in lines. What was used, and a strict form for models that keep to one, come with the first online model.
- There is one list of problems, `ModelProblem`. Three names in it stand in files on people's Macs, so they stay, and no new one is written there.
- **Quotes** are checked in one place, `Quote.find`: the words must stand in the passage, or they are dropped. Ties go through it. Two checks stay apart on purpose. An idea is dictated, so its words may be a little off. And where a fact is in the book now is a question about the book, whoever found it.
- **A model and the line before it** go together, as `SharedModel`. `ReadingModel` and `IdeaAsker` take one.
- **Stopping:** each key press stops reading on this Mac, as today. Online it lets the one question finish, since it is paid already.
- **Trying again:** as today. A second time at once, then a rest. The service's own waiting time wins.
- **One question at a time** per model, for all open books together. The author's own comes before reading. Waiting doesn't count as a slow answer. The next one goes only when the model has really stopped with the one before, also if nobody waits for that one any more. A model that doesn't stop within ten seconds counts as lost.
- **How long an answer may take:** on this Mac a minute for names, 20 seconds for a phrase and three minutes for a chapter. Then it is given up and asked once more. A model that costs something has no such limit in the reading, or a slow answer would be paid, thrown away and paid again. The helper waits ten minutes for it.
- **What is kept:** the answer, the fingerprint of the passage, the job and the model, in the same file as before, to the letter. The answers of a second model stand beside the old ones, and those of the first are there again when the author goes back. Until a new model has read a passage, what the one before found there stays. What the author decided is in the book, apart from all this, and always wins. So changing the model loses nothing.
- **No sentences in that file.** docs/READING.md promises it. A quote is kept as its place in the passage and read from the book again.

**Go or Swift: Swift.** docs/PLAN.md has decided it already: the app has the models and the keys, and the engine gets neither keys nor network. Looking again gives the same answer.

| | The engine's code in Go | A Swift client |
| --- | --- | --- |
| Sandbox | The engine would need the network. Today it can't send the book anywhere, and that is worth keeping | One small part gets it |
| Key | Through a command-line tool, and else into a settings file | The keychain directly |
| Answers | Free text only | Strict forms, what was used, clear problems |
| Models | Names are written into the code | Asked from the service |
| Upkeep | About 260 useful lines, in code we keep unchanged | About the same, ours |

**Where the network is.** The app can't go online at all today. It should stay so. A small helper inside the app gets the permission, and nothing else: no files, only one question with its key. Then "nothing leaves without a yes" is checked in one place. Even a model on this Mac needs that permission, and [only our code](#7-what-could-go-wrong) holds it to this Mac there.

**The helper** is built. Its inside is `OnlineHelper` in `Packages/OnlineModels`, and `App/OnlineHelper` makes a program of it. The check of the built app fails if the app itself gets the network, or the helper anything more than that.

- **It can be told nine things:** list a service's models, try one out, ask a question about a book, note a yes, for everything or for one job alone, note that the author wants more read, note that they ask about a few words themselves, take a yes back, and show the yeses and what was sent. Words of a book leave only with a question. The try-out has its own invented page, and whoever calls can't put in another.
- **It keeps the yes itself,** by book and address, so nobody can claim to have one. That and the list of what was sent are two files in its own folder. It has no right to any other. A yes that can't be read is no yes.
- **What it can't know** is whether the author clicked. So the app has one place that notes a yes, `ConsentButton.swift` in `Packages/ModelPages`, behind the button of the question. `Tools/PackageChecks/one_place.py` fails if anything else does, and holds the same for the network and the keychain.
- **It notes first and sends then,** as "maybe". What comes back makes it sent, or takes it away again if it surely never left. If noting fails, nothing is sent.
- **Whether a question may still go** is asked at the last moment, because it can stand in line for minutes. The reading has a gate that Pause, closing the book and another model shut at once. The app asks it when the question's turn comes, and again when the key is there. The helper looks once more whether anybody still waits, and whether the yes holds, right before it sends.
- **Every number from outside has its limits in one place** (`Count`), and so have a waiting time (a day), an answer (16 MB, and 200,000 bytes of words), a list of models (2,000) and the lines a job reads (`AnswerLines`, 300).
- **The yeses stay out of backups,** so an older copy can't bring back one that was taken back. After moving to another Mac or drive every book asks again, because its file is another one there.
- **A key belongs to an address.** The helper sends it nowhere else, and doesn't follow a service that sends it on.
- **Services' own error texts stay in the helper,** because some repeat what was sent. The app gets the reason as one of a fixed list (`OnlineProblem`), and has its own words for each.
- **It stops at twice the amount** the author was shown, counted in words and before each question. Whoever asks says what it sends (`questions(for:)`), and the same words are shown before and counted after. Only the second question about names is guessed, because it depends on the first answer. Ties and facts of chapters where nobody is known yet are counted as if all of each went, and short phrases by how often there is one. Then the app asks again, about what is left.
- **Stopping** ends the question at the service too.
- **`OnlineModel`** is the app's side: a `LanguageModel` like Apple's. `OnlineState` remembers why nothing is asked, for a service, a model or a book. A wrong key waits for the author. Busy waits a minute, or as long as the service says, and gives up after three more tries. Being offline never gives up.

**The pages** are in `Packages/ModelPages`: `Models` (who does what, for all open books together), `Adding`, `ConsentPage`, `ModelsSettings`, `SentPage` and `ModelStrip`. They have no network and no keychain. `App/Sources/OnlineParts.swift` hands both in, and `ModelReading.swift` puts them where the reading is.

- **Text size:** the app hands in its own, because macOS tells its setting only to Apple's apps. A sheet gets wider with it, and where the screen ends its words scroll and its buttons stay. The words inside the Mac's own menus keep their size.
- **A long name of a model** is cut in its middle in the strip and in menus, and stands in full where there is room, for VoiceOver, and in the note under the pointer.

**Keys** are behind `KeyStore`. `KeychainKeys` is the real one. It is compiled and was never run. The entries stay on this Mac and don't go to iCloud. They are in the older of the Mac's two keychains, because the newer one needs a profile from Apple besides the certificate.

**A build with the certificate and one without** are two apps to macOS. So each has entries of its own, named after who signed it, and neither writes over the other's key or removes it. A build that has none looks whether another one does, which needs no permission, and says: "Another version of this app keeps the key." The yeses stand in the helper's folder. macOS may ask before another build gets to it, and if it doesn't get there, every book asks again and says why.

**Signing.** `Config/Signing.xcconfig` names the certificate and its team. Git ignores the file, and a check fails if either gets into the project. Without the file everything builds as before.

**Apple's own way to plug in other models** came with macOS 27. The app runs from macOS 26, and that way hides what went wrong and what was used. Anthropic's piece for it is a beta. So not now. It can become one more model behind the boundary. Apple's cloud model is only for apps from the App Store, so it isn't possible for now.

**New services.** Five ways of talking cover them: the one most services copied from OpenAI, Anthropic's, Ollama's and LM Studio's own (only in these can the app set how much text fits), and Apple's.

- A service is one entry in a table, `Service.known`: name, address, way of talking, its pages, and everything the app says about it and no other. That is what its models are called, what a key costs, what it does with a text and when we looked, and how its keys begin. A test says which words a new one still lacks.
- **Google** (1 January 2027) talks the copied way, at the address it has for that. Its list doesn't say what a model is for, so the app goes by the names: what is made for pictures, sound, live talk, search or robots is left out. "models/" before a name isn't shown and isn't sent.
- **One that was typed in before the app knew it** becomes the known one as soon as the choices are read, because key, yes and answers go by the address. Nothing is asked or paid again.
- New **models** appear by themselves, from the service's list.
- New **services** work at once through "Another service". A row with a name comes with an update.
- The table is not loaded from the internet. That would be a request nobody said yes to, and whoever changed the table could send books elsewhere.

**Testing without sending anything**

- Window tests add a model from an invented service, `App/Sources/RehearsalModels.swift`. All of that file is left out of the app people get. `one_place.py` fails if a line of it isn't, and app.yml looks for its words in what was built, in the build for tests too, so that finding nothing means something.
- Every job is tested with an invented model, as today.
- The ways of talking are tested with recorded answers, put in place of the network: good ones, each problem, a broken form, a cut-off answer, a slow one.
- A test that no request goes out without a yes, and one that the key never stands in a log, a file or an error.
- The keychain is behind a protocol, with an invented one in tests.
- How good a model is, is measured on public-domain novels, by hand and by whoever has the key. Never in the automatic checks.

## 7. What could go wrong

| | What stops it |
| --- | --- |
| Instructions hidden in an imported text | The passage is marked as a text to read. A model can only answer in a form. It can't open, send or change anything. The worst is a wrong suggestion. Marking alone doesn't stop it, the missing powers do |
| An invented quote | Plain search. Not in the passage, not shown |
| A real quote that doesn't prove the tie | Search can't see that. The author sees the quote beside the question, and decides |
| An answer in another shape | Dropped, asked once more, then the passage waits. The app never guesses |
| An answer after the text changed | The fingerprint no longer fits, so it is dropped |
| Two jobs at once | One line per model. The same passage is never asked twice |
| 16 GB of memory | See below |
| Endless paid questions through a mistake | A stop at twice the amount shown. Then it asks |
| A link to a bad address in "Another service" | Only secure addresses. So another computer at home without one doesn't work at first. The key goes only to the address it was entered for |
| Another program answers in place of Ollama | Can't be ruled out. It would have to run on this Mac already |

**A model on a Mac with 16 GB.** A model of 8 billion parts takes about 5 GB and fits. One of 14 takes 9 and is tight. One of 30 takes 19 and doesn't. LM Studio says that those under 7 often can't keep to a form. So 8 is the size to try. The app warns before a model that is too big, asks one question at a time, and lets the model go when reading is done. It waits when memory is short. Ollama cuts to about 4,000 tokens on such a Mac unless told otherwise, so the app sets it, and checks how much was really read.

**Programs on this Mac** are entries in `Service.onThisMac`: Ollama and LM Studio. Everything about them was looked up on 1 January 2027, and no real one was ever asked.

- **The right, as it is.** macOS has one right for all connections (`network.client`), and one to this Mac needs it too. The helper has it already. The app itself still has none. **macOS can't hold the helper to this Mac. Our code does:** what is made for this Mac (`Way.isForThisMac`) goes only to `127.0.0.1`. A name is refused, "localhost" too, because it is looked up first and can lead somewhere else. So is every other address. Nothing is sent on to another one, and no proxy set up on the Mac gets it. The helper looks at the address before every connection, and the transport looks again. Tests pin each of these (`ThisMacTests`, `TransportTests`).
- **What can't be known:** whether a program that answers here passes the words on. Ollama says so itself for its online models. Another program in Ollama's place could lie.
- **Ollama** answers at 127.0.0.1:11434 under [`/api/tags`](https://docs.ollama.com/api/tags) and [`/api/chat`](https://docs.ollama.com/api/chat). An address somebody changed isn't found.
- **Its online models ask for a yes,** like a service. They have `remote_host` or `remote_model` in the list, or "cloud" at the end of the name. Where a model runs is asked of Ollama right before every question, and the app's word isn't taken for it. One that runs here needs no yes, and "What was sent" has nothing of it, because nothing was.
- **Nothing starts by itself.** "Add a model" looks every three seconds while it is open, so a program that is opened meanwhile appears. A list loads no model. One is loaded when the author picked it and presses Check. Nothing is ever downloaded, and a program is opened only by a button that says so.
- **Reading** goes as with Apple's model, by itself, and it stops when the author writes. Each answer gets two minutes more, with LM Studio too, because the model may have to be loaded and is slower. If Ollama isn't open, the strip says so, with "Open Ollama", and reading goes on by itself once it is.
- **How much text fits** is set by the app: 8,192 tokens with less than 24 GB of memory, else 16,384. It is the same each time, or Ollama loads the model again. A text that is too long is an error there and isn't cut. Models that think are told not to.
- **What fits the Mac:** the size of the file and a gigabyte for 8,000 tokens of text, against the memory. Up to half of it is fine, up to seven tenths makes the Mac slow, more is too big. On 16 GB that is the 5, 9 and 19 GB above. The app says so in the list and below it, picks the largest that fits well, and forbids nothing. It is worked out from sizes, not measured.
- **A build from before this** can't read an address on this Mac. Whoever goes back to one has to add their models again. Keys stay in the keychain.

**What is different with LM Studio.** It answers at 127.0.0.1:1234 under [`/api/v1/models`](https://lmstudio.ai/docs/developer/rest/list) and [`/api/v1/chat`](https://lmstudio.ai/docs/developer/rest/chat), with `store: false`, so it keeps no chat.

- **It always asks for a yes, like a service online.** Somebody can link another computer there, and [that one may answer](https://lmstudio.ai/docs/developer/core/lmlink). The list and the answers don't say which computer it was. So the app says "On this Mac or another of yours", the question explains why it comes, and "What was sent" lists it.
- **Its server has to be on,** under Developer. The app can't see whether only that is missing, so the row names both.
- **It doesn't say that an answer was cut off.** One that took all the tokens it was given counts as cut off.
- **Its pages don't say what its errors look like.** Only the plain ones are understood. The rest is "can't be reached" and is tried again. The first try with a real one should look at this.
- **A token** is only needed if the author turned that on there. The app has no place for one and says where to turn it off.

## 8. Order, and what is costly to change

| | Step | What the author has after it |
| --- | --- | --- |
| 1 | The boundary, with Apple's model behind it and the three jobs moved onto it | Nothing new. It must find the same as before |
| 2 | Certificate, keychain, the helper, the yes, what was sent, adding a model, the try-out, Anthropic and one more. Built, and never tried with a real key | Online models |
| 3 | Ties for the People board, measured on a public-domain novel. Built: the question, the check, the way in, the author's answers, the measuring ([FACTS.md](FACTS.md#who-is-what-to-whom)). Open: a model that is good enough | **A People board with people in it** |
| 4 | The rows per job (built), other services with a name of their own, facts as a job of their own (built, [FACTS.md](FACTS.md#what-a-model-that-reads-whole-chapters-finds)) | Choice, and cards with more on them |
| 5 | Ollama and LM Studio. Built, and never tried with a real one | A stronger model with nothing sent, on a Mac that can run one |
| 6 | Ask me something, wording, critique, each with a proposal of its own | |

Online comes before local, because the author wants to choose among services, and a Mac with 16 GB can't run the big local models.

**Costly to change later**

| Decision | Decided | Why it is costly |
| --- | --- | --- |
| What a yes covers | Book and service. What it was told to be for is remembered | A yes given for less can't be stretched to more |
| Where the network is | Only in the helper | Hard to take back from the app once parts use it |
| How answers are kept | With passage, job and model, without sentences | Else everything is read, and paid, again |
| What the author decides | Apart from any model | It is in the book's file |
| The passage apart from the instructions | From the first job | Else every job is rewritten |

## Tried, and not sure

**Tried:** the size of Apple's model was read on this Mac. The pictures were drawn and looked at. No model was called, no key was used, and nothing was sent but requests for public pages.

**Not sure**

- How many ties any model finds. That is what step 3 measures, and the whole order leans on it.
- How many facts any model finds, and how many of them are worth a line on a card. Only the checks were tried, with invented answers.
- The cost, until one real novel is read.
- How the keychain behaves, with and without a certificate. The code for it was never run. Nor was it seen what macOS does with the helper's folder when the signature changes.
- Whether an old copy of the whole Mac, such as a snapshot of the drive, can bring back a yes. Leaving it out of backups doesn't cover that.
- Whether the helper starts inside the signed app. The way to it was tested with both ends in one program, and the app with it was only built. So nobody has yet pressed these buttons in the app itself, only off screen in tests.
- Whether real services answer as their pages say. All answers in the tests are invented in the shape of those pages.
- Whether a real Ollama refuses a text that is too long instead of cutting it. The app asks it to, and only Ollama's source names that setting.
- Whether a local model at 8 billion parts is good enough in languages other than English.

**Pages the rest rests on:** prices of [Anthropic](https://platform.claude.com/docs/en/about-claude/pricing), [OpenAI](https://developers.openai.com/api/docs/pricing) and [Google](https://aistudio.google.com/docs/pricing); Ollama on [text length](https://docs.ollama.com/context-length) and its [online models](https://docs.ollama.com/cloud); LM Studio on [forms](https://lmstudio.ai/docs/developer/openai-compat/structured-output) and [other computers](https://lmstudio.ai/docs/lmlink); Apple on [the keychain](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains), [its cloud model](https://developer.apple.com/private-cloud-compute/) and [plugging in other models](https://developer.apple.com/videos/play/wwdc2026/339/).

## Help with wording

The author's reason is the measure for all of it: "I want it in the sidebar so you don't have anything obstructed and can judge the fit." They chose it over a small panel at the words.

- **It comes only when called:** from a right click on selected words, the panel of Aa, or the Edit menu. For one word it is called "Another word", for more "Another way to say this". Help is for up to six sentences, and never gives more text than was selected (`WordingRules`).
- **It borrows the inspector's place** (`WordingBeside`, `WindowFit.lend`), for as long as it is needed. Afterwards the inspector is as it was, open or closed, with the same page. Whoever asks for the inspector meanwhile gets it. Dragging the panel away ends the help.
- **The column of text stays where it is in the window** when the panel comes and goes, as far as there is room (`SectionEditor.holdsColumn`).
- **In a window without room beside the page** the same panel stands below it, across the whole width and in less than half the height (`PageHost.showBelow`). The page gets shorter and not narrower, so its lines stay as they are, and it moves just as far as the words and a line on each side of them need. When the window is made wider, the panel goes beside the page.
- **A version stands clean in its place on the page,** as if it were written there, with a quiet tint on what is new (`TriedWords`, `SectionEditor.tryOut`). "As it was", or the same key again, shows the author's own words in the same place. What a version leaves out can't be seen in it, so the panel says so on the chosen one: "Left out: “…”". VoiceOver says which words are new.
- **The project hears nothing of it** until "Use", and that is one undo. Escape, closing, writing on, any command and another chapter put the author's own words back first.
- **Keys:** the arrows go through the versions and the author's own words, a number chooses one, Space goes back and forth, Return uses what stands on the page, Escape leaves. A click on the page leaves the panel open, for reading around the sentence, with nothing chosen any more. Escape there leaves as well, once nobody nearer to the keyboard has a use for it, such as the find bar or a letter that is still being composed (`ProjectSplitController.cancelOperation`). Return never sends words to a service for the first time.
- **When there is nothing to show** the panel says why and what helps: no model, no network, refused, nothing in the way, versions that don't keep to the words, words that changed meanwhile.

**Unfinished:**

1. It is out of sight in the app people get. `OnlineParts.offersWording` is the one switch, and it is on in rehearsals only. It goes on when the window tests (`App/UITests/WordingTests.swift`) have passed on GitHub. They were written and compiled, and never ran.
2. There is no shortcut yet. The author chooses it.
3. No real model was ever asked, so nobody knows yet how good the versions are, or how often "nothing gets in the way" is the answer.
