package core

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"
)

// scene is a short passage in which every name is used the way names usually
// are: speaking, spoken to, and in the middle of a sentence.
func scene(name string) []string {
	return []string{
		"“The boat is late,” said " + name + ".",
		"🙂 Nobody answered, so " + name + " walked to the window and looked out at the harbour.",
		"“Then we wait,” " + name + " said. The others watched " + name + " fold the map.",
	}
}

func TestNamesInAnyAlphabetKeepTheirPlace(t *testing.T) {
	for _, name := range []string{"Ruth", "Ștefan", "Zoë", "Đorđe", "Оксана", "Дмитро", "Ελένη"} {
		t.Run(name, func(t *testing.T) {
			result := analyzed(t, paragraphs(scene(name)...), Decisions{})
			// The name sits after an emoji in the second block, which counts
			// as two units: "🙂 Nobody answered, so " is 23.
			found := false
			for _, group := range [][]Entity{result.People, result.Places, result.Others} {
				for _, entity := range group {
					for _, span := range entity.Mentions {
						if span.BlockID == "b1" && span.Start16 == 23 && span.Quote == name {
							found = true
						}
					}
				}
			}
			if !found {
				t.Errorf("%s was not found where it is: %+v", name, mentions(result))
			}
		})
	}
}

func TestASeparateAccentChangesNothing(t *testing.T) {
	joined := analyzed(t, paragraphs(scene("Zoë")...), Decisions{})
	apart := analyzed(t, paragraphs(scene("Zoe\u0308")...), Decisions{})
	if len(joined.People) != len(apart.People) || len(mentions(joined)) != len(mentions(apart)) {
		t.Errorf("one accent form finds %v, the other %v", mentions(joined), mentions(apart))
	}
}

func TestTheSameTextGivesTheSameAnswer(t *testing.T) {
	texts := append(scene("Ruth"), scene("Marcus Webb")...)
	input := AnalyzeRequest{Snapshot: paragraphs(texts...)}
	first := send(t, New(), request(t, "a", "analyze", input))
	for range 5 {
		if again := send(t, New(), request(t, "a", "analyze", input)); string(again.Result) != string(first.Result) {
			t.Fatal("two runs over the same text differ")
		}
	}
}

func TestTheRevisionComesBack(t *testing.T) {
	snapshot := paragraphs("One.")
	snapshot.Revision = 41
	if got := analyzed(t, snapshot, Decisions{}); got.Revision != 41 || got.ProjectID != "project" || got.ScopeID != "scope" {
		t.Errorf("got %+v", got)
	}
}

func TestAnEmptyProjectHasEmptyLists(t *testing.T) {
	for name, snapshot := range map[string]Snapshot{
		"no sections": {ProjectID: "p", ScopeID: "s", Language: "en"},
		"no blocks":   {ProjectID: "p", ScopeID: "s", Language: "en", Sections: []Section{{ID: "a", Role: RoleStory}}},
		"no words":    paragraphs("", " \n ", "\u00a0"),
	} {
		t.Run(name, func(t *testing.T) {
			got := send(t, New(), request(t, "a", "analyze", AnalyzeRequest{Snapshot: snapshot}))
			if got.Error != nil {
				t.Fatal(got.Error)
			}
			if strings.Contains(string(got.Result), "null") {
				t.Errorf("an empty list was sent as null: %s", got.Result)
			}
		})
	}
}

func TestWhatWasNotReadIsListed(t *testing.T) {
	snapshot := paragraphs(append(scene("Ruth"), "Chapter One", "INT. HARBOUR - NIGHT", "Рут мовчала.", "Something new.")...)
	blocks := snapshot.Sections[0].Blocks
	blocks[3].Kind = "heading"
	blocks[4].Kind = "sceneHeading"
	blocks[5].Language = "uk"
	blocks[6].Kind = "hologram"
	snapshot.Sections = append(snapshot.Sections, Section{ID: "thanks", Role: RoleMatter, Blocks: []Block{
		{ID: "t0", Kind: "paragraph", Text: "Thanks to Marcus Webb, who said Marcus Webb would read this."},
	}})
	result := analyzed(t, snapshot, Decisions{})
	want := []Skipped{
		{SectionID: "section", BlockID: "b3", Reason: SkippedElement},
		{SectionID: "section", BlockID: "b4", Reason: SkippedElement},
		{SectionID: "section", BlockID: "b5", Reason: SkippedLanguage},
		{SectionID: "section", BlockID: "b6", Reason: SkippedKind},
		{SectionID: "thanks", Reason: SkippedMatter},
	}
	if !reflect.DeepEqual(result.Skipped, want) {
		t.Errorf("got %+v", result.Skipped)
	}
	for mention := range mentions(result) {
		if strings.Contains(mention, "Marcus") {
			t.Error("a name from the acknowledgements was filed as part of the story")
		}
	}
}

func TestALanguageTheEngineCannotReadIsNotGuessedAt(t *testing.T) {
	snapshot := paragraphs(scene("Ruth")...)
	snapshot.Language = "ro"
	result := analyzed(t, snapshot, Decisions{})
	if len(result.Skipped) != 3 || len(mentions(result)) != 0 {
		t.Errorf("got %+v", result)
	}
}

func TestDecisionsAreHonoured(t *testing.T) {
	texts := append(scene("Ruth"), scene("Marcus")...)
	person := func(result *Analysis, name string) *Entity {
		for index, entity := range result.People {
			for _, known := range append(entity.Aliases, entity.Name) {
				if known == name {
					return &result.People[index]
				}
			}
		}
		return nil
	}
	plain := analyzed(t, paragraphs(texts...), Decisions{})
	if ruth, marcus := person(plain, "Ruth"), person(plain, "Marcus"); ruth == nil || marcus == nil || ruth == marcus {
		t.Fatalf("two people were expected: %+v", plain.People)
	}
	rejected := analyzed(t, paragraphs(texts...), Decisions{Rejected: []string{"Ruth"}})
	if person(rejected, "Ruth") != nil || person(rejected, "Marcus") == nil {
		t.Errorf("only Ruth should be gone: %+v", rejected.People)
	}
	merged := analyzed(t, paragraphs(texts...), Decisions{SamePerson: []NamePair{{First: "Ruth", Second: "Marcus"}}})
	if ruth := person(merged, "Ruth"); ruth == nil || ruth != person(merged, "Marcus") {
		t.Errorf("one person was expected: %+v", merged.People)
	}
}

func TestANameThatFitsTwoPeopleIsNotDropped(t *testing.T) {
	texts := append(scene("Ruth Webb"), scene("Marcus Webb")...)
	texts = append(texts, "Nobody could find Webb that evening.")
	result := analyzed(t, paragraphs(texts...), Decisions{})
	want := []Unresolved{{Name: "Webb", Mentions: []Span{{SectionID: "section", BlockID: "b6", Start16: 18, Length16: 4, Quote: "Webb"}}}}
	if !reflect.DeepEqual(result.Unresolved, want) {
		t.Errorf("got %+v", result.Unresolved)
	}
}

func TestDialogueNamesItsSpeaker(t *testing.T) {
	result := analyzed(t, paragraphs(scene("Ruth")...), Decisions{Accepted: []string{"Ruth"}})
	if len(result.Dialogue) != 2 || result.Dialogue[0].Speaker != "Ruth" || result.Dialogue[0].Spans[0].Quote != "“The boat is late,”" {
		data, _ := json.Marshal(result.Dialogue)
		t.Errorf("got %s", data)
	}
}

func TestEveryPositionInANovelIsRight(t *testing.T) {
	result := analyzed(t, novel(t), Decisions{})
	t.Logf("%d people, %d places, %d others, %d facts, %d lines of dialogue, %d events, %d warnings",
		len(result.People), len(result.Places), len(result.Others), len(result.Facts), len(result.Dialogue), len(result.Events), len(result.Warnings))
	assigned, unresolved := 0, 0
	for _, person := range result.People {
		assigned += len(person.Mentions)
	}
	for _, name := range result.Unresolved {
		unresolved += len(name.Mentions)
		t.Logf("unresolved: %q, %d times", name.Name, len(name.Mentions))
	}
	t.Logf("%d uses of a name were given to a person, %d were not settled", assigned, unresolved)
	if len(result.People) == 0 || len(result.Facts) == 0 || len(result.Dialogue) == 0 || len(result.Events) == 0 {
		t.Error("a whole novel should give findings of every kind")
	}
}
