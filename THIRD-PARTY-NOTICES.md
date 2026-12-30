# Third-party notices

This project includes work by other people. Each entry was written from the licence file that comes with that work, not from a package listing. What could not be confirmed is marked **Not confirmed**.

## In the engine library

These are linked into the library an app embeds, so an app that ships it must include this section. A check on every pull request compares the list with what is really linked.

### Draftline Studio

Source: https://github.com/DraftlineStudio/draftlinestudio, commit `56bbe3976d7ff457c8ea03599f467662294bd048`. Copyright (c) 2026 Draftline contributors. [MIT licence](#mit-licence).

### Go modules

| Module | Copyright | Licence |
|---|---|---|
| `github.com/jdkato/prose/v3` v3.0.0 | (c) 2017-2026 Joseph Kato | MIT |
| `gopkg.in/neurosnap/sentences.v1` v1.0.6 | (c) 2015 Eric Bower | MIT |
| `golang.org/x/text` v0.39.0 | 2009 The Go Authors | BSD, three clauses |

Prose adds this to its licence:

```text
This project includes work derived from the following, each under the MIT
License. Their notices are reproduced in the relevant source files.

Averaged perceptron part-of-speech tagger (package tag)
    Copyright (c) 2013 Matthew Honnibal
    https://explosion.ai/blog/part-of-speech-pos-tagger-in-python

Punkt sentence segmentation customizations (package segment)
    Copyright (c) 2015 Eric Bower
    https://github.com/neurosnap/sentences

The embedded models in tag/aptagmodel and ner/maxentmodel are trained
artifacts distributed under the same terms as this project.
```

**Not confirmed:** which texts the models inside these two modules were trained on. Prose states that its models are under its own MIT terms. Sentences ships a model for English without saying where it came from.

### The Go runtime and standard library

Copyright 2009 The Go Authors. [BSD licence](#bsd-licence), with an additional patent grant that is in Go's `PATENTS` file.

### MIT licence

This text applies to Draftline Studio, prose and sentences, each with its own copyright line above.

```text
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### BSD licence

This text applies to Go and `golang.org/x/text`.

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## In the source, but not in the library

These come with Draftline Studio's source. They are not linked into the engine library today. Read their terms again before using any of them.

### Dictionaries

In `Engine/draftline/wails/internal/speller/data`, for American, British, Canadian and Australian English. The full notices are beside them in the `README-SCOWL-*.txt` files and must travel with the dictionaries.

- Word lists from SCOWL and the English Speller Database, copyright 2000-2026 Kevin Atkinson, under a permissive licence that asks for its notice to be kept
- Australian additions, copyright 2016 Benjamin Titze
- Affix rules from Geoff Kuenning's Ispell, copyright 1993, BSD style
- `en-supplement.txt` is Draftline's own

### Fonts

In `Engine/draftline/wails/internal/export/fonts`, all under the SIL Open Font License 1.1, with the full licence beside each as `*-OFL.txt`. The fonts may be bundled and embedded. They may not be sold on their own, and a changed version may not use a reserved name.

| Font | Copyright |
|---|---|
| Cinzel Decorative | (c) 2012 Natanael Gama, reserved name "Cinzel" |
| EB Garamond | 2017 The EB Garamond Project Authors |
| Great Vibes | 2015 The Great Vibes Pro Project Authors |
| IBM Plex Mono | (c) 2017 IBM Corp., reserved name "Plex" |
| Lato | (c) 2010-2014 tyPoland Lukasz Dziedzic, reserved name "Lato" |
| Merriweather | 2016 The Merriweather Project Authors, reserved name "Merriweather" |
| Orbitron | 2018 The Orbitron Project Authors, reserved name "Orbitron" |

### Other Go modules

Named in Draftline's `go.mod` for its own app.

| Licence | Modules |
|---|---|
| MIT | `codeberg.org/go-pdf/fpdf` v0.12.0, `github.com/wailsapp/wails/v2` v2.15.0, `github.com/zalando/go-keyring` v0.2.8, `github.com/bep/debounce` v1.2.1, `github.com/danieljoos/wincred` v1.2.3, `github.com/go-ole/go-ole` v1.3.0, `github.com/labstack/echo/v4` v4.13.3, `github.com/labstack/gommon` v0.4.2, `github.com/leaanthony/go-ansi-parser` v1.6.1, `github.com/leaanthony/gosod` v1.0.4, `github.com/leaanthony/slicer` v1.6.0, `github.com/leaanthony/u` v1.1.1, `github.com/mattn/go-colorable` v0.1.13, `github.com/mattn/go-isatty` v0.0.20, `github.com/rivo/uniseg` v0.4.7, `github.com/samber/lo` v1.49.1, `github.com/valyala/bytebufferpool` v1.0.0, `github.com/valyala/fasttemplate` v1.2.2, `github.com/wailsapp/go-webview2` v1.0.22, `github.com/wailsapp/mimetype` v1.4.1 |
| Unlicense or MIT | `git.sr.ht/~jackmordaunt/go-toast/v2` v2.0.3 |
| Apache 2.0 | `github.com/ebitengine/purego` v0.11.0, `github.com/tkrajina/go-reflector` v0.5.8 |
| BSD, two or three clauses | `github.com/godbus/dbus/v5` v5.2.2, `github.com/google/uuid` v1.6.0, `github.com/gorilla/websocket` v1.5.3, `github.com/pkg/browser` v0.0.0-20240102092130-5ac0b6a4141c, `github.com/pkg/errors` v0.9.1, `golang.org/x/crypto` v0.53.0, `golang.org/x/image` v0.41.0, `golang.org/x/net` v0.56.0, `golang.org/x/sys` v0.46.0 |
| ISC style | `github.com/jchv/go-winloader` v0.0.0-20210711035445-715c2860da7e |

**Not confirmed:** `github.com/neurosnap/sentences` v1.0.6 appears only as a checksum in `go.sum`; its licence was not read. The npm packages of Draftline's own interface were not checked, because nothing here builds or ships it.

## Used only to check the code

These are downloaded by the checks on GitHub. They are not in this repository, not linked into anything here, and never part of the app.

| What | Copyright | Licence |
|---|---|---|
| `DocumentFormat.OpenXml` and `DocumentFormat.OpenXml.Framework` 3.3.0, which check exported Word files | (c) .NET Foundation and Contributors | [MIT](#mit-licence) |
| `System.IO.Packaging` 8.0.1, which those two need | (c) .NET Foundation and Contributors | [MIT](#mit-licence) |

LibreOffice, from Ubuntu's own packages, reads the same files in those checks as a separate program.

## Test texts

The texts in `Engine/Fixtures` are in the public domain or invented. [Their sources](Engine/Fixtures/README.md) are listed beside them. The texts in `Packages/WordFiles` and `Packages/StoryMemory` are invented.
