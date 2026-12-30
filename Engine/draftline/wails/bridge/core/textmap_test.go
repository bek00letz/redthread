package core

import (
	"math/rand/v2"
	"strings"
	"testing"
	"unicode/utf16"

	"draftline/internal/plaintext"

	"golang.org/x/text/unicode/norm"
)

func blocksOf(texts ...string) []Block { return paragraphs(texts...).Sections[0].Blocks }

func TestPositionsCountUTF16(t *testing.T) {
	const (
		family = "👨‍👩‍👧"     // 8 units
		split  = "Zoe\u0308" // Zoë with its accent apart: 4 units, 5 bytes
	)
	cases := []struct {
		name, text, find string
		start, length    int
		quote            string
	}{
		{"plain", "Ask Ruth.", "Ruth", 4, 4, "Ruth"},
		{"after an emoji", "🙂 Ruth", "Ruth", 3, 4, "Ruth"},
		{"after joined emoji", family + " Ruth", "Ruth", 9, 4, "Ruth"},
		{"accented", "Ask Ștefan.", "Ștefan", 4, 6, "Ștefan"},
		{"Cyrillic", "Ask Оксана.", "Оксана", 4, 6, "Оксана"},
		{"accent apart", "Ask " + split + ".", "Zoë", 4, 4, split},
		{"after a separate accent", split + " and Ruth", "Ruth", 9, 4, "Ruth"},
		{"between wide gaps", "Ruth \t  Ann", "Ruth Ann", 0, 11, "Ruth \t  Ann"},
		{"no-break space", "Mr.\u00a0Ruth", "Mr. Ruth", 0, 8, "Mr.\u00a0Ruth"},
		{"markup in the text", "a <b> &amp; Ruth", "Ruth", 12, 4, "Ruth"},
		{"leading space", "   Ruth", "Ruth", 3, 4, "Ruth"},
		{"line break", "Ann,\r\nRuth", "Ruth", 6, 4, "Ruth"},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			section := newSectionText("section", blocksOf("Before.", test.text))
			at := strings.Index(section.plain, test.find)
			if at < 0 {
				t.Fatalf("%q is not in %q", test.find, section.plain)
			}
			want := Span{SectionID: "section", BlockID: "b1", Start16: test.start, Length16: test.length, Quote: test.quote}
			if got := section.spans(at, at+len(test.find)); len(got) != 1 || got[0] != want {
				t.Fatalf("got %+v, want %+v", got, want)
			}
		})
	}
}

func TestASpanAcrossBlocksBecomesOneForEach(t *testing.T) {
	blocks := blocksOf("First one.", "Second.", "Third one.")
	blocks[2].SceneID = "another"
	section := newSectionText("section", blocks)
	if section.plain != "First one.\n\nSecond.\n\n* * *\n\nThird one." {
		t.Fatalf("got %q", section.plain)
	}
	got := section.spans(strings.Index(section.plain, "one."), strings.Index(section.plain, " one.")+len(" one."))
	if len(got) != 1 || got[0].Quote != "one." {
		t.Fatalf("got %+v", got)
	}
	got = section.spans(strings.Index(section.plain, "one."), len(section.plain)-len(" one."))
	quotes := []string{}
	for _, span := range got {
		quotes = append(quotes, span.BlockID+"="+span.Quote)
	}
	if strings.Join(quotes, " ") != "b0=one. b1=Second. b2=Third" {
		t.Fatalf("got %v", quotes)
	}
	if marker := strings.Index(section.plain, sceneMarker); section.spans(marker, marker+len(sceneMarker)) != nil {
		t.Error("a scene marker is not the author's text")
	}
}

// checkSection proves the two facts every position rests on, for any text:
// upstream reads exactly the plain text, and every part of it maps back.
func checkSection(t *testing.T, texts ...string) {
	t.Helper()
	section := newSectionText("section", blocksOf(texts...))
	if read := plaintext.StripHTMLForAnalysis(section.html()); read != section.plain {
		t.Fatalf("upstream reads %q, the bridge has %q", read, section.plain)
	}
	units := map[string][]uint16{}
	for _, block := range section.blocks {
		units[block.ID] = utf16.Encode([]rune(block.Text))
	}
	squash := func(text string) string { return strings.Join(strings.Fields(norm.NFC.String(text)), " ") }
	for _, piece := range section.runs {
		for _, span := range section.spans(piece.start, piece.end) {
			if got := string(utf16.Decode(units[span.BlockID][span.Start16 : span.Start16+span.Length16])); got != span.Quote {
				t.Fatalf("%+v is really %q", span, got)
			}
		}
	}
	whole := []string{}
	for _, span := range section.spans(0, len(section.plain)) {
		whole = append(whole, squash(span.Quote))
	}
	if got, want := strings.Join(whole, " "), squash(section.plain); got != want {
		t.Fatalf("the parts give %q, the whole is %q", got, want)
	}
}

// awkward holds pieces that have broken text code before.
var awkward = []string{
	"a", "Ruth", "Ștefan", "Оксана", "e\u0301", "\u0301", " \u0301", "👨‍👩‍👧", "🇷🇴", "한", "\u1112\u1161\u11ab",
	" ", "  ", "\t", "\n", "\r\n", "\u00a0", "\u2028", "\u3000", "\u200b", "\ufeff", "\x00", "<", ">", "&amp;", "&#8217;",
	"<h1>", "</p>", "<br>", "***", "* * *", "“", "”", "’", "-", ".", "\u212b", "ﬁ", "\ufffd",
}

func TestAnyTextMapsBack(t *testing.T) {
	random := rand.New(rand.NewPCG(1, 2))
	for range 5_000 {
		texts := make([]string, 1+random.IntN(4))
		for index := range texts {
			var text strings.Builder
			for range random.IntN(12) {
				text.WriteString(awkward[random.IntN(len(awkward))])
			}
			texts[index] = text.String()
		}
		checkSection(t, texts...)
	}
}

func FuzzAnyTextMapsBack(f *testing.F) {
	for _, piece := range awkward {
		f.Add(piece+"x", "y"+piece)
	}
	f.Fuzz(func(t *testing.T, first, second string) {
		// JSON cannot deliver invalid UTF-8; the envelope refuses it.
		checkSection(t, strings.ToValidUTF8(first, ""), strings.ToValidUTF8(second, ""))
	})
}
