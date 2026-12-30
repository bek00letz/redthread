package core

import (
	"html"
	"sort"
	"strings"
	"unicode"
	"unicode/utf16"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// The engine reads each section as one string of plain text and reports byte
// offsets into it. The app thinks in blocks and UTF-16. sectionText is the
// bridge between the two: the plain text, and where every piece of it came
// from.
//
// Three things differ between the two texts, and all three are mapped:
//
//   - Accents. "é" can be one character or two, and the engine splits a name at
//     a separate accent mark. The plain text always uses the single form.
//   - Whitespace. The engine collapses runs of it; so does the plain text.
//   - Scene breaks. The engine finds scenes by a marker paragraph; the app has
//     real scenes. A marker is added between them and maps to nothing.

const sceneMarker = "* * *"

// run says that plain[start:end] came from one place in one block. In a linear
// run every byte is one byte and one UTF-16 unit of the original, which is
// most English text. Any other run is a single unit that is never cut.
type run struct {
	start, end       int
	block            int
	from16, to16     int
	fromByte, toByte int
	linear           bool
}

type sectionText struct {
	id     string
	blocks []Block
	plain  string
	runs   []run
}

// newSectionText joins blocks into the text the engine will see.
func newSectionText(id string, blocks []Block) *sectionText {
	section := &sectionText{id: id, blocks: blocks}
	var plain strings.Builder
	paragraph := func() {
		if plain.Len() > 0 {
			plain.WriteString("\n\n")
		}
	}
	scene, started := "", false
	for index, block := range blocks {
		if isBlank(block.Text) {
			continue
		}
		if started && block.SceneID != scene {
			paragraph()
			plain.WriteString(sceneMarker)
		}
		scene, started = block.SceneID, true
		paragraph()
		section.append(&plain, index, block.Text)
	}
	section.plain = plain.String()
	return section
}

func isBlank(text string) bool { return strings.TrimSpace(text) == "" }

// append adds one block's text, single accents and single spaces, recording
// where each piece came from.
func (s *sectionText) append(plain *strings.Builder, block int, text string) {
	add := func(piece string, from16, to16, fromByte, toByte int) {
		start := plain.Len()
		plain.WriteString(piece)
		linear := len(piece) == 1 && to16-from16 == 1 && toByte-fromByte == 1
		if last := len(s.runs) - 1; linear && last >= 0 {
			if previous := &s.runs[last]; previous.linear && previous.block == block && previous.end == start &&
				previous.to16 == from16 && previous.toByte == fromByte {
				previous.end, previous.to16, previous.toByte = plain.Len(), to16, toByte
				return
			}
		}
		s.runs = append(s.runs, run{start, plain.Len(), block, from16, to16, fromByte, toByte, linear})
	}

	// A gap is held back until something follows it, so a block never starts
	// or ends with whitespace.
	type gap struct {
		open, line                     bool
		from16, to16, fromByte, toByte int
	}
	var pending gap
	written := false

	var segments norm.Iter
	segments.InitString(norm.NFC, text)
	at16 := 0
	for !segments.Done() {
		fromByte := segments.Pos()
		segment := string(segments.Next())
		toByte := segments.Pos()
		from16 := at16
		at16 += length16(text[fromByte:toByte])

		// A segment is one character with its accents. An accent can sit on a
		// space, so the space is split off and the rest kept.
		first, size := utf8.DecodeRuneInString(segment)
		if unicode.IsSpace(first) {
			if !pending.open {
				pending = gap{open: true, from16: from16, fromByte: fromByte}
			}
			pending.line = pending.line || isLineBreak(first)
			pending.to16, pending.toByte = at16, toByte
			segment = segment[size:]
			if segment == "" {
				continue
			}
		}
		if pending.open && written {
			separator := " "
			if pending.line {
				separator = "\n"
			}
			add(separator, pending.from16, pending.to16, pending.fromByte, pending.toByte)
		}
		pending = gap{}
		add(segment, from16, at16, fromByte, toByte)
		written = true
	}
}

func isLineBreak(r rune) bool {
	return r == '\n' || r == '\r' || r == '\u0085' || r == '\u2028' || r == '\u2029'
}

func length16(text string) int {
	total := 0
	for _, r := range text {
		total += utf16.RuneLen(r)
	}
	return total
}

// html is the section in the form upstream stores chapters.
func (s *sectionText) html() string {
	if s.plain == "" {
		return ""
	}
	var out strings.Builder
	out.Grow(len(s.plain) + len(s.plain)/16)
	for _, paragraph := range strings.Split(s.plain, "\n\n") {
		out.WriteString("<p>")
		out.WriteString(strings.ReplaceAll(html.EscapeString(paragraph), "\n", "<br>"))
		out.WriteString("</p>")
	}
	return out.String()
}

// spans maps plain[start:end] back to the blocks it came from: one span for
// each block it touches, none for a scene marker.
func (s *sectionText) spans(start, end int) []Span {
	if start < 0 || end > len(s.plain) || start >= end {
		return nil
	}
	first := sort.Search(len(s.runs), func(i int) bool { return s.runs[i].end > start })
	var spans []Span
	open, from16, to16, fromByte, toByte := -1, 0, 0, 0, 0
	flush := func() {
		if open >= 0 {
			block := s.blocks[open]
			spans = append(spans, Span{
				SectionID: s.id, BlockID: block.ID,
				Start16: from16, Length16: to16 - from16,
				Quote: block.Text[fromByte:toByte],
			})
		}
	}
	for _, piece := range s.runs[first:] {
		if piece.start >= end {
			break
		}
		a16, b16, aByte, bByte := piece.from16, piece.to16, piece.fromByte, piece.toByte
		if piece.linear {
			if skip := start - piece.start; skip > 0 {
				a16, aByte = a16+skip, aByte+skip
			}
			if skip := piece.end - end; skip > 0 {
				b16, bByte = b16-skip, bByte-skip
			}
		}
		if piece.block != open {
			flush()
			open, from16, fromByte = piece.block, a16, aByte
		}
		to16, toByte = b16, bByte
	}
	flush()
	return spans
}
