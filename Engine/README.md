# The engine

The engine reads a book on this computer and reports who is in it, where they are, what is said and what may not add up. It is the Go core of [Draftline Studio](https://github.com/DraftlineStudio/draftlinestudio), used unmodified, with a small bridge of ours beside it.

| Folder | What it is |
|---|---|
| `draftline/` | Draftline Studio, exactly as published. Never edit it here. |
| `draftline/wails/bridge/` | Ours: the C library an app links. Its [README](draftline/wails/bridge/README.md) describes the requests. It sits inside Draftline's Go module because Go only lets code there use the parts it needs. |
| `Service/` | Ours: the separate, sandboxed process that runs the library, and a test host that stands in for the app. |
| `Fixtures/` | Test texts, with their sources and marking rules. |

An app talks to the engine through [`Packages/EngineClient`](../Packages/EngineClient).

## Where it comes from

- **Source:** https://github.com/DraftlineStudio/draftlinestudio
- **Commit:** `56bbe3976d7ff457c8ea03599f467662294bd048`, also in `draftline/wails/bridge/core/upstream-revision.txt`, which the scripts and the library read
- **Licence:** MIT, kept at `draftline/LICENSE`. Everything else it brings is listed in [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

`verify-upstream.sh` compares the folder with that commit. It runs on every pull request.

## Updating

1. Start from a clean branch and choose a full commit hash.
2. `git subtree pull --prefix Engine/draftline https://github.com/DraftlineStudio/draftlinestudio <commit> --squash`
3. Put the same hash in `upstream-revision.txt` and above.
4. Compare `draftline/wails/analysis.go` and `analysis_budget.go` with `bridge/core/analyze.go`, which follows their order of steps.
5. Read upstream's licence files again, and `draftline/wails/internal/styleinspect/data/`, which may gain data under other terms.
6. Open a pull request. If the recorded accuracy moves, say why, then record the new numbers in `Fixtures/accuracy.json`.

**Merge with a merge commit.** `git subtree` finds the last update through notes in the commit history, and squashing or rebasing throws them away. If that has happened, delete `Engine/draftline` except `wails/bridge`, add the new commit with `git subtree add` on a separate branch, and move the bridge back in.

## Building

`Service/assemble.sh` builds everything on a Mac with Go (the version in `go-version`) and Xcode, and prints where the test host is. The tests in `Service/` then run it.
