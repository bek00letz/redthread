# The bridge

A C library with three functions, declared in [`include/engine.h`](include/engine.h): call, cancel and free. A call takes one JSON request and returns one JSON response. The library takes text and returns findings. It accepts no file path, key or address.

The Go types in [`core/protocol.go`](core/protocol.go) are the definition; this page is the overview.

## Requests

```json
{ "protocol": 1, "id": "any unique text", "operation": "analyze", "payload": { } }
```

A response repeats the protocol and ID and has either a `result` or an `error` with a `code` and a `message`. Messages never contain the author's text. A field the bridge does not know is refused, so a mistake shows up at once.

| Operation | State |
|---|---|
| `info` | Engine, commit, protocol, operations and languages |
| `analyze` | Reads one snapshot of text |
| `check`, `suggest`, `export`, `readDraftline`, `writeDraftline` | Answer `notSupportedYet` |

| Error code | Meaning |
|---|---|
| `malformed`, `invalidPayload`, `unknownOperation`, `unsupportedProtocol`, `tooLarge` | The request is wrong. Sending it again will not help. |
| `notSupportedYet` | Planned, not built |
| `cancelled` | Stopped by a cancel |
| `internal` | The engine could not do it |

## Analyze

The payload is a **snapshot** (project, scope, revision, language, and sections of blocks) and the author's **decisions** (names that are one person, names accepted, names rejected).

- **Scope** is one story world. Pieces that share no world are sent separately, so their people never mix.
- **Section role** is `story` or `matter`. Matter, such as a title page, is not read.
- **Scene IDs** on blocks tell the engine where scenes change.
- **Kinds** read as prose: `paragraph`, `quote`, `letter`, `verseLine`, `footnote`, `action`, `dialogue`. Headings, cues and similar elements are not read: they say outright what they are, so the app reads those itself.
- **Language:** English only. Other text is not guessed at.

A name that fits several people, such as a surname a family shares, is returned under `unresolved` and not assigned to anyone.

Everything left out is listed in `skipped` with a reason.

Every finding points at the text with spans: section ID, block ID, start and length in **UTF-16 units**, and the exact quote. When the block no longer holds that quote there, the finding is out of date.

IDs of findings link one result together and mean nothing in the next. Anything that must last, such as an author's decision, is kept by name.

## What to know

- **One analysis at a time.** Others wait their turn.
- **Cancelling** works between steps, not inside one.
- **A crash ends the process.** The engine works in threads this code cannot guard, so the library must run in a process of its own. macOS starts the first replacement at once, but makes a service that keeps crashing wait 10 seconds.
- **Memory:** the only text kept between requests is in upstream's cache of parsed paragraphs, which has a fixed limit.

`-tags faultinjection` adds operations that crash, hang and try to leave the sandbox, for the tests. The shipping build has none of them, which is also tested.
