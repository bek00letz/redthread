package core

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"unicode/utf16"
)

// fixtures is Engine/Fixtures, shared with the Swift tests.
const fixtures = "../../../../Fixtures"

func readFixture(t testing.TB, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(fixtures, name))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

type answer struct {
	Protocol int             `json:"protocol"`
	ID       string          `json:"id"`
	Result   json.RawMessage `json:"result"`
	Error    *Error          `json:"error"`
}

func send(t testing.TB, engine *Engine, input []byte) answer {
	t.Helper()
	return read(t, engine.Call(input))
}

func read(t testing.TB, output []byte) answer {
	t.Helper()
	var got answer
	if err := json.Unmarshal(output, &got); err != nil {
		t.Fatalf("the response is not JSON: %v", err)
	}
	if got.Protocol != ProtocolVersion {
		t.Fatalf("the response says protocol %d", got.Protocol)
	}
	if (got.Error == nil) == (len(got.Result) == 0) {
		t.Fatal("a response carries a result or an error, and never both")
	}
	return got
}

func request(t testing.TB, id, operation string, payload any) []byte {
	t.Helper()
	body, err := json.Marshal(payload)
	if err != nil {
		t.Fatal(err)
	}
	data, err := json.Marshal(Request{Protocol: ProtocolVersion, ID: id, Operation: operation, Payload: body})
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// paragraphs makes a snapshot with one story section and one block for each
// text, all in one scene.
func paragraphs(texts ...string) Snapshot {
	section := Section{ID: "section", Role: RoleStory}
	for index, text := range texts {
		section.Blocks = append(section.Blocks, Block{ID: fmt.Sprintf("b%d", index), SceneID: "scene", Kind: "paragraph", Text: text})
	}
	return Snapshot{ProjectID: "project", ScopeID: "scope", Revision: 1, Language: "en", Sections: []Section{section}}
}

// novel reads the public-domain novel, one section for each chapter.
func novel(t testing.TB) Snapshot {
	t.Helper()
	snapshot := Snapshot{ProjectID: "novel", ScopeID: "scope", Revision: 1, Language: "en-GB"}
	for _, line := range strings.Split(strings.TrimSpace(readFixture(t, "pride-and-prejudice.txt")), "\n\n") {
		if title, ok := strings.CutPrefix(line, "# "); ok {
			id := fmt.Sprintf("s%d", len(snapshot.Sections)+1)
			snapshot.Sections = append(snapshot.Sections, Section{ID: id, Role: RoleStory, Blocks: []Block{{ID: id + "-title", Kind: "heading", Text: title}}})
			continue
		}
		section := &snapshot.Sections[len(snapshot.Sections)-1]
		section.Blocks = append(section.Blocks, Block{ID: fmt.Sprintf("%s-%d", section.ID, len(section.Blocks)), SceneID: section.ID, Kind: "paragraph", Text: line})
	}
	return snapshot
}

func analyzed(t testing.TB, snapshot Snapshot, decisions Decisions) *Analysis {
	t.Helper()
	got := send(t, New(), request(t, "analyze", "analyze", AnalyzeRequest{Snapshot: snapshot, Decisions: decisions}))
	if got.Error != nil {
		t.Fatal(got.Error)
	}
	var result Analysis
	if err := json.Unmarshal(got.Result, &result); err != nil {
		t.Fatal(err)
	}
	checkSpans(t, snapshot, &result)
	return &result
}

// checkSpans holds the bridge to its main promise: every position it returns
// is the position of the quote it returns, in the block the app sent.
func checkSpans(t testing.TB, snapshot Snapshot, result *Analysis) {
	t.Helper()
	units := map[string][]uint16{}
	for _, section := range snapshot.Sections {
		for _, block := range section.Blocks {
			units[section.ID+"/"+block.ID] = utf16.Encode([]rune(block.Text))
		}
	}
	bad := 0
	check := func(finding string, spans []Span) {
		if len(spans) == 0 {
			t.Errorf("%s points nowhere", finding)
		}
		for _, span := range spans {
			text, known := units[span.SectionID+"/"+span.BlockID]
			end := span.Start16 + span.Length16
			if known && span.Length16 > 0 && span.Start16 >= 0 && end <= len(text) &&
				string(utf16.Decode(text[span.Start16:end])) == span.Quote {
				continue
			}
			if bad++; bad <= 5 {
				t.Errorf("%s: %+v does not match the text", finding, span)
			}
		}
	}
	for _, group := range [][]Entity{result.People, result.Places, result.Others} {
		for _, entity := range group {
			check("entity", entity.Mentions)
		}
	}
	for _, name := range result.Unresolved {
		check("unresolved name", name.Mentions)
	}
	for _, fact := range result.Facts {
		check("fact "+fact.Kind, fact.Spans)
	}
	for _, line := range result.Dialogue {
		check("dialogue", line.Spans)
	}
	for _, event := range result.Events {
		check("event", event.Spans)
	}
	for _, warning := range result.Warnings {
		check("warning "+warning.Kind, warning.Spans)
	}
	if bad > 5 {
		t.Errorf("%d positions in all do not match the text", bad)
	}
}

// mentions returns every quote the engine filed under any name, with the block
// and position it was found at.
func mentions(result *Analysis) map[string]bool {
	found := map[string]bool{}
	for _, group := range [][]Entity{result.People, result.Places, result.Others} {
		for _, entity := range group {
			for _, span := range entity.Mentions {
				found[fmt.Sprintf("%s@%s:%d+%d", span.Quote, span.BlockID, span.Start16, span.Length16)] = true
			}
		}
	}
	return found
}
