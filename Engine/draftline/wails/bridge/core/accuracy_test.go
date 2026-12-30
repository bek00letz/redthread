package core

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"
)

// The passages marked by hand; Engine/Fixtures/README.md has the rules.
var passages = []string{
	"pride-and-prejudice-chapter-3", "dracula-chapter-1", "treasure-island-chapter-7", "two-alphabets",
}

// mark is one name in a passage, as a person marked it.
type mark struct {
	id            string
	block         string
	start, length int
}

type markedPassage struct {
	texts          []string
	people, places []mark
}

var markPattern = regexp.MustCompile(`\{([pl]):([a-z0-9-]+)\|([^}]+)\}`)

func marked(t *testing.T, name string) markedPassage {
	t.Helper()
	var passage markedPassage
	for index, line := range strings.Split(strings.TrimSpace(readFixture(t, "names/"+name+".txt")), "\n\n") {
		var text strings.Builder
		at := 0
		for _, found := range markPattern.FindAllStringSubmatchIndex(line, -1) {
			text.WriteString(line[at:found[0]])
			surface := line[found[6]:found[7]]
			entry := mark{id: line[found[4]:found[5]], block: fmt.Sprintf("b%d", index), start: length16(text.String()), length: length16(surface)}
			if line[found[2]:found[3]] == "p" {
				passage.people = append(passage.people, entry)
			} else {
				passage.places = append(passage.places, entry)
			}
			text.WriteString(surface)
			at = found[1]
		}
		text.WriteString(line[at:])
		if strings.ContainsAny(text.String(), "{}|") {
			t.Fatalf("%s, paragraph %d: a mark is broken", name, index+1)
		}
		passage.texts = append(passage.texts, text.String())
	}
	return passage
}

// score compares one kind of finding with the marks. Mentions are single
// uses of a name; names are distinct people or places.
type score struct {
	Marked     int `json:"marked"`     // uses of a name in the passage
	Found      int `json:"found"`      // filed as the right kind
	Confused   int `json:"confused"`   // of those found, filed under someone else
	Unresolved int `json:"unresolved"` // fits several people, and reported so
	Misfiled   int `json:"misfiled"`   // filed as another kind
	Missed     int `json:"missed"`     // not found at all
	Wrong      int `json:"wrong"`      // findings of this kind that are not
	Names      int `json:"names"`      // distinct people or places
	NamesFound int `json:"namesFound"` // of those, found at least once
	Split      int `json:"split"`      // one person or place filed as several
	Mixed      int `json:"mixed"`      // one entry holding several of them
	WrongNames int `json:"wrongNames"` // entries with nothing right in them
	Sure       int `json:"sure"`       // uses under the right name it is sure of
	SureButNot int `json:"sureButNot"` // all other uses it is sure of
}

func touches(entry mark, span Span) bool {
	return entry.block == span.BlockID && span.Start16 < entry.start+entry.length && entry.start < span.Start16+span.Length16
}

// owners says whose entry it is when the engine's name for it leaves no doubt.
// A passage cannot show this by itself: every "Mr. Bingley" in the chapter may
// sit together, tidily, under his sister's name. The last three are people from
// other chapters; "Catherine" is what the engine calls Lady Catherine.
var owners = map[string]string{
	"Elizabeth Bennet": "elizabeth", "Jane Bennet": "jane", "Caroline Bingley": "caroline-bingley",
	"William Lucas": "sir-william", "Maria Lucas": "maria-lucas", "Mary King": "mary-king",
	"Catherine": "lady-catherine",
}

// compare counts the uses in an entry that are about its owner as right, and
// the others as confused. Where the name does not settle who that is, it is
// whoever most of the uses are about.
func compare(marks []mark, right, others []Entity, unresolved []Unresolved, inside func(Span) bool) score {
	result := score{Marked: len(marks)}
	names, found := map[string]bool{}, map[string]map[string]bool{}
	hit := make([]bool, len(marks))
	for _, entry := range marks {
		names[entry.id] = true
	}
	for _, entity := range right {
		here, ids := 0, map[string]int{}
		for _, span := range entity.Mentions {
			if !inside(span) {
				continue
			}
			here++
			correct := false
			for index, entry := range marks {
				if touches(entry, span) {
					correct, hit[index] = true, true
					ids[entry.id]++
				}
			}
			if !correct {
				result.Wrong++
			}
		}
		owned := 0
		owner, clear := owners[entity.Name]
		for id, count := range ids {
			if !clear || id == owner {
				owned = max(owned, count)
			}
			result.Confused += count
		}
		result.Confused -= owned
		if entity.Status == "accepted" {
			result.Sure += owned
			result.SureButNot += here - owned
		}
		if here == 0 {
			continue
		}
		switch len(ids) {
		case 0:
			result.WrongNames++
		case 1:
		default:
			result.Mixed++
		}
		for id := range ids {
			if found[id] == nil {
				found[id] = map[string]bool{}
			}
			found[id][entity.ID] = true
		}
	}
	for index, entry := range marks {
		if hit[index] {
			result.Found++
			continue
		}
		at := func(spans []Span) bool {
			return slices.ContainsFunc(spans, func(span Span) bool { return touches(entry, span) })
		}
		switch {
		case slices.ContainsFunc(unresolved, func(name Unresolved) bool { return at(name.Mentions) }):
			result.Unresolved++
		case slices.ContainsFunc(others, func(entity Entity) bool { return at(entity.Mentions) }):
			result.Misfiled++
		default:
			result.Missed++
		}
	}
	result.Names, result.NamesFound = len(names), len(found)
	for _, entries := range found {
		if len(entries) > 1 {
			result.Split++
		}
	}
	return result
}

type passageScore struct {
	Passage string `json:"passage"`
	People  score  `json:"people"`
	Places  score  `json:"places"`
	// PlacesInFacts counts places the engine names as a location in its facts,
	// which is a second and separate way it finds them.
	PlacesInFacts score `json:"placesInFacts"`
}

func measure(name string, passage markedPassage, result *Analysis, inside func(Span) bool) passageScore {
	settings := []Entity{}
	for _, fact := range result.Facts {
		if fact.Kind == "setting.location" && (fact.Qualifier == "proper" || fact.Qualifier == "reference") {
			settings = append(settings, Entity{ID: strings.ToLower(fact.Value), Mentions: fact.Spans})
		}
	}
	return passageScore{
		Passage:       name,
		People:        compare(passage.people, result.People, slices.Concat(result.Places, result.Others), result.Unresolved, inside),
		Places:        compare(passage.places, result.Places, slices.Concat(result.People, result.Others), result.Unresolved, inside),
		PlacesInFacts: compare(passage.places, settings, nil, nil, inside),
	}
}

// TestAccuracy records how well the engine finds people and places. It sets no
// bar: it fails only when the numbers move, so that an engine update cannot
// change what the author sees without anyone noticing.
func TestAccuracy(t *testing.T) {
	scores := []passageScore{}
	everywhere := func(Span) bool { return true }
	for _, name := range passages {
		passage := marked(t, name)
		result := analyzed(t, paragraphs(passage.texts...), Decisions{})
		scores = append(scores, measure(name, passage, result, everywhere))
		logEntities(t, name, result, everywhere)
	}

	// The engine learns names from the whole book, so a passage on its own is
	// harder than the same passage in place. This is the same one in place.
	passage := marked(t, passages[0])
	book := novel(t)
	chapter := &book.Sections[2]
	for index, text := range passage.texts {
		block := &chapter.Blocks[index+1] // the first is the heading
		if block.Text != text {
			t.Fatalf("paragraph %d of the passage is not the novel's", index+1)
		}
		block.ID = fmt.Sprintf("b%d", index)
	}
	inside := func(span Span) bool { return strings.HasPrefix(span.BlockID, "b") }
	result := analyzed(t, book, Decisions{})
	scores = append(scores, measure(passages[0]+", in the whole novel", passage, result, inside))
	logEntities(t, "the whole novel", result, inside)

	report := table(scores)
	t.Log("\n" + report)
	if path := os.Getenv("ACCURACY_REPORT"); path != "" {
		if err := os.WriteFile(path, []byte(report), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	got, err := json.MarshalIndent(scores, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	want, err := os.ReadFile(filepath.Join(fixtures, "accuracy.json"))
	if err != nil || strings.TrimSpace(string(want)) != string(got) {
		t.Errorf("the recorded numbers in Engine/Fixtures/accuracy.json do not match. If the change is understood, record these:\n%s", got)
	}
}

func table(scores []passageScore) string {
	var out strings.Builder
	out.WriteString("| Passage | Kind | Uses marked | Found | Of those, under the wrong person | Unsettled | Filed as something else | Missed | Wrong | Names found | Split | Mixed | Wrong names | Sure and right | Sure and wrong |\n")
	out.WriteString("|---|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|\n")
	for _, entry := range scores {
		for _, row := range []struct {
			kind string
			score
		}{{"People", entry.People}, {"Places", entry.Places}, {"Places, from facts", entry.PlacesInFacts}} {
			fmt.Fprintf(&out, "| %s | %s | %d | %d | %d | %d | %d | %d | %d | %d of %d | %d | %d | %d | %d | %d |\n", entry.Passage, row.kind,
				row.Marked, row.Found, row.Confused, row.Unresolved, row.Misfiled, row.Missed, row.Wrong, row.NamesFound, row.Names, row.Split, row.Mixed, row.WrongNames, row.Sure, row.SureButNot)
		}
	}
	return out.String()
}

func logEntities(t *testing.T, passage string, result *Analysis, inside func(Span) bool) {
	for _, group := range [][]Entity{result.People, result.Places, result.Others} {
		for _, entity := range group {
			here, everywhere := map[string]int{}, map[string]int{}
			for _, span := range entity.Mentions {
				everywhere[span.Quote]++
				if inside(span) {
					here[span.Quote]++
				}
			}
			if len(here) > 0 {
				t.Logf("%s: %s, %s, %q: %v, in the whole text %v", passage, entity.Kind, entity.Status, entity.Name, here, everywhere)
			}
		}
	}
	for _, name := range result.Unresolved {
		if count := len(slices.DeleteFunc(slices.Clone(name.Mentions), func(span Span) bool { return !inside(span) })); count > 0 {
			t.Logf("%s: unresolved, %q: %d", passage, name.Name, count)
		}
	}
}
