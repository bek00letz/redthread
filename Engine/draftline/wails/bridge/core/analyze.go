package core

import (
	"context"
	"encoding/json"
	"runtime"
	"runtime/debug"
	"sort"
	"strings"
	"sync"

	"draftline/internal/continuity"
	"draftline/internal/dialogue"
	"draftline/internal/indexing"
	"draftline/internal/lingua"
	"draftline/internal/plaintext"
	"draftline/internal/plotwalk"
	"draftline/internal/types"
)

// prose lists the elements read as story text. Structural elements state their
// facts outright (a cue names its speaker), so the app reads those itself and
// nothing here guesses at them.
var prose = map[string]bool{
	"paragraph": true, "quote": true, "letter": true, "verseLine": true,
	"footnote": true, "action": true, "dialogue": true,
}

var structural = map[string]bool{
	"heading": true, "sceneHeading": true, "characterCue": true,
	"parenthetical": true, "transition": true, "stageDirection": true,
}

func (e *Engine) analyze(ctx context.Context, payload json.RawMessage) (any, *Error) {
	var request AnalyzeRequest
	if len(payload) == 0 || decodeStrictly(payload, &request) != nil {
		return nil, fail(CodeInvalidPayload, "the payload has missing or unexpected fields")
	}
	return e.analyzeSnapshot(ctx, request, nil)
}

// analyzeSnapshot runs upstream's local pipeline in upstream's order (see
// AnalyzeBook in ../../analysis.go), without the parts that only feed its own
// screens. progress is called from upstream's workers.
func (e *Engine) analyzeSnapshot(ctx context.Context, request AnalyzeRequest, progress func()) (*Analysis, *Error) {
	if problem := validate(request.Snapshot); problem != nil {
		return nil, problem
	}
	select {
	case e.analysis <- struct{}{}:
		defer func() { <-e.analysis }()
	case <-ctx.Done():
		return nil, cancelled()
	}
	// The analysis uses far more memory than its result keeps.
	defer debug.FreeOSMemory()

	sections, skipped := readable(request.Snapshot)
	book := types.BookData{}
	bytes := 0
	for _, section := range sections {
		content := section.html()
		// Every position below rests on upstream reading exactly this text. If
		// an update changes that, refuse rather than point at the wrong words.
		if plaintext.StripHTMLForAnalysis(content) != section.plain {
			return nil, fail(CodeInternal, "the engine reads this text differently from the bridge")
		}
		bytes += len(content)
		book.Body = append(book.Body, types.ChapterItem{ID: section.id, Content: content})
	}
	book.Analysis.EntityResolution = rules(request.Decisions)

	pool := budget(runtime.NumCPU(), bytes)
	if !parse(ctx, sections, pool.Workers) {
		return nil, cancelled()
	}

	indexed := indexing.IndexBookWithOptions(&book, pool)
	if !indexed.Success {
		return nil, fail(CodeInternal, "the engine could not index the text")
	}
	book = indexed.Book
	if ctx.Err() != nil {
		return nil, cancelled()
	}
	report := func(types.StoryAnalysisProgress) {}
	if progress != nil {
		report = func(types.StoryAnalysisProgress) { progress() }
	}
	book.Analysis.Evidence = indexing.AnalyzeEvidenceWithOptions(&book, report, pool)
	if ctx.Err() != nil {
		return nil, cancelled()
	}
	chapters := indexing.AllChapters(&book)
	book.Analysis.Dialogue = dialogue.Analyze(&book, chapters, nil)
	if ctx.Err() != nil {
		return nil, cancelled()
	}
	book.Analysis.Plotwalk = plotwalk.Analyze(&book, chapters, nil)
	if ctx.Err() != nil {
		return nil, cancelled()
	}
	warnings := continuity.Build(book)
	if ctx.Err() != nil {
		return nil, cancelled()
	}
	return collect(request.Snapshot, book, warnings, sections, skipped), nil
}

func validate(snapshot Snapshot) *Error {
	if snapshot.ProjectID == "" || snapshot.ScopeID == "" || snapshot.Language == "" {
		return fail(CodeInvalidPayload, "the snapshot needs a project ID, a scope ID and a language")
	}
	sections := map[string]bool{}
	blocks := map[string]bool{}
	for _, section := range snapshot.Sections {
		if section.ID == "" || sections[section.ID] {
			return fail(CodeInvalidPayload, "every section needs an ID of its own")
		}
		sections[section.ID] = true
		if section.Role != RoleStory && section.Role != RoleMatter {
			return fail(CodeInvalidPayload, "a section has an unknown role")
		}
		for _, block := range section.Blocks {
			if block.ID == "" || blocks[block.ID] {
				return fail(CodeInvalidPayload, "every block needs an ID of its own")
			}
			blocks[block.ID] = true
			if block.Kind == "" {
				return fail(CodeInvalidPayload, "a block has no kind")
			}
		}
	}
	return nil
}

// readable picks out the text the engine can read and lists the rest.
func readable(snapshot Snapshot) ([]*sectionText, []Skipped) {
	sections := []*sectionText{}
	skipped := []Skipped{}
	for _, section := range snapshot.Sections {
		if section.Role == RoleMatter {
			skipped = append(skipped, Skipped{SectionID: section.ID, Reason: SkippedMatter})
			continue
		}
		blocks := []Block{}
		for _, block := range section.Blocks {
			language := block.Language
			if language == "" {
				language = snapshot.Language
			}
			reason := ""
			switch {
			case structural[block.Kind]:
				reason = SkippedElement
			case !prose[block.Kind]:
				reason = SkippedKind
			case !reads(language):
				reason = SkippedLanguage
			}
			if reason != "" {
				skipped = append(skipped, Skipped{SectionID: section.ID, BlockID: block.ID, Reason: reason})
				continue
			}
			blocks = append(blocks, block)
		}
		sections = append(sections, newSectionText(section.ID, blocks))
	}
	return sections, skipped
}

// reads compares only the language, so "en-GB" and "en_US" both count.
func reads(tag string) bool {
	primary := strings.ToLower(tag)
	if cut := strings.IndexAny(primary, "-_"); cut >= 0 {
		primary = primary[:cut]
	}
	for _, language := range languages {
		if primary == language {
			return true
		}
	}
	return false
}

func rules(decisions Decisions) *types.EntityData {
	data := &types.EntityData{Version: 1}
	for _, pair := range decisions.SamePerson {
		data.MergeRules = append(data.MergeRules, types.MergeRule{Name1: pair.First, Name2: pair.Second})
	}
	for _, name := range decisions.Accepted {
		data.Decisions = append(data.Decisions, types.EntityDecision{Names: []string{name}, Status: "accepted"})
	}
	for _, name := range decisions.Rejected {
		data.Decisions = append(data.Decisions, types.EntityDecision{Names: []string{name}, Status: "rejected"})
	}
	return data
}

// budget follows upstream's balanced profile (../../analysis_budget.go), which
// lives in its main package and cannot be imported.
func budget(cores, bytes int) indexing.AnalysisPoolOptions {
	pool := indexing.AnalysisPoolOptions{Workers: max(1, min(4, (cores+1)/2))}
	if bytes >= 750_000 {
		pool.MaxInFlightBytes = 4 << 20
		pool.MaxBatchBytes = 512 << 10
	}
	return pool
}

// parse runs the language model over each section ahead of upstream's own
// pass, which then finds the work done. Upstream cannot be interrupted; this
// can, between sections, and it is the longest step. It reports whether every
// section was parsed.
func parse(ctx context.Context, sections []*sectionText, workers int) bool {
	jobs := make(chan string)
	var group sync.WaitGroup
	for range workers {
		group.Add(1)
		go func() {
			defer group.Done()
			for text := range jobs {
				lingua.Chapter(text)
			}
		}()
	}
	finished := true
	for _, section := range sections {
		if ctx.Err() != nil {
			finished = false
			break
		}
		select {
		case jobs <- section.plain:
		case <-ctx.Done():
			finished = false
		}
		if !finished {
			break
		}
	}
	close(jobs)
	group.Wait()
	return finished && ctx.Err() == nil
}

// collect turns upstream's records into findings located in the app's text.
// A record that points at no text of the author's is left out.
func collect(snapshot Snapshot, book types.BookData, report types.ContinuityReport, sections []*sectionText, skipped []Skipped) *Analysis {
	result := &Analysis{
		ProjectID: snapshot.ProjectID, ScopeID: snapshot.ScopeID, Revision: snapshot.Revision,
		People: []Entity{}, Places: []Entity{}, Others: []Entity{}, Unresolved: []Unresolved{}, Facts: []Fact{},
		Dialogue: []Dialogue{}, Events: []Event{}, Warnings: []Warning{}, Skipped: skipped,
	}
	locate := func(section, start, end int) []Span {
		if section < 0 || section >= len(sections) {
			return nil
		}
		return sections[section].spans(start, end)
	}

	collectEntities(result, book, locate)

	type place struct{ section, start, end int }
	records := map[string]place{}
	for _, fact := range book.Analysis.Plotwalk.Facts {
		records[fact.ID] = place{fact.ChapterIndex, fact.StartOffset, fact.EndOffset}
		spans := locate(fact.ChapterIndex, fact.StartOffset, fact.EndOffset)
		if len(spans) == 0 {
			continue
		}
		rule := fact.Producer
		if fact.Rule != "" {
			rule += "/" + fact.Rule
		}
		result.Facts = append(result.Facts, Fact{
			ID: fact.ID, Kind: fact.Type, Subjects: list(fact.SubjectNames), Value: fact.Object,
			Qualifier: fact.Qualifier, Confidence: fact.Confidence, Rule: rule, Spans: spans,
		})
	}
	for _, span := range book.Analysis.Dialogue.Spans {
		if spans := locate(span.ChapterIndex, span.StartOffset, span.EndOffset); len(spans) > 0 {
			result.Dialogue = append(result.Dialogue, Dialogue{
				ID: span.ID, Speaker: span.SpeakerName, Confidence: span.Confidence, Rule: span.Attribution, Spans: spans,
			})
		}
	}
	result.EventsTruncated = book.Analysis.Evidence.Truncated
	for _, record := range book.Analysis.Evidence.Records {
		records[record.ID] = place{record.ChapterIndex, record.StartOffset, record.EndOffset}
		if spans := locate(record.ChapterIndex, record.StartOffset, record.EndOffset); len(spans) > 0 {
			result.Events = append(result.Events, Event{
				ID: record.ID, Kind: record.EvidenceType, People: list(record.CharacterNames),
				Times: list(record.TimeExpressions), Confidence: record.Confidence, Spans: spans,
			})
		}
	}
	for _, signal := range report.Signals {
		spans := []Span{}
		for _, source := range signal.Sources {
			if at, ok := records[source.EvidenceID]; ok {
				spans = append(spans, locate(at.section, at.start, at.end)...)
			}
		}
		if len(spans) > 0 {
			result.Warnings = append(result.Warnings, Warning{
				ID: signal.ID, Kind: signal.Kind, Category: signal.Category, Severity: signal.Severity,
				People: list(signal.CharacterNames), Confidence: signal.Confidence, Spans: spans,
			})
		}
	}
	return result
}

func collectEntities(result *Analysis, book types.BookData, locate func(section, start, end int) []Span) {
	resolved := book.Analysis.EntityResolution
	mentions := make(map[string]types.MentionRecord, len(resolved.Mentions))
	for _, mention := range resolved.Mentions {
		mentions[mention.ID] = mention
	}
	place := func(mention types.MentionRecord) []Span {
		return locate(mention.Chapter, mention.CharOffset, mention.CharOffset+len(mention.Text))
	}
	// Two people can share a surname; upstream tells them apart by the name on
	// the character record, not on the entity.
	names := map[string]string{}
	for _, character := range book.StoryBible.Characters {
		names[character.ID] = character.Name
	}
	for _, record := range resolved.Entities {
		if record.DetectionStatus == "rejected" {
			continue
		}
		at := make([]types.MentionRecord, 0, len(record.MentionIDs))
		seen := map[string]bool{}
		for _, id := range record.MentionIDs {
			if mention, ok := mentions[id]; ok && !seen[id] {
				seen[id] = true
				at = append(at, mention)
			}
		}
		sort.SliceStable(at, func(i, j int) bool {
			if at[i].Chapter != at[j].Chapter {
				return at[i].Chapter < at[j].Chapter
			}
			return at[i].CharOffset < at[j].CharOffset
		})
		spans := []Span{}
		for _, mention := range at {
			spans = append(spans, place(mention)...)
		}
		if len(spans) == 0 {
			continue
		}
		name := names[record.ID]
		if name == "" {
			name = record.Canonical
		}
		entity := Entity{
			ID: record.ID, Kind: record.Kind, Name: name, Aliases: list(record.Aliases), Titles: list(record.Titles),
			Status: record.DetectionStatus, Confidence: record.DetectionScore, Mentions: spans,
		}
		switch record.Kind {
		case "person":
			result.People = append(result.People, entity)
		case "place":
			result.Places = append(result.Places, entity)
		default:
			result.Others = append(result.Others, entity)
		}
	}

	groups := map[string]int{}
	for _, id := range resolved.UnresolvedMentionIDs {
		mention := mentions[id]
		spans := place(mention)
		if len(spans) == 0 {
			continue
		}
		group, known := groups[mention.Text]
		if !known {
			group = len(result.Unresolved)
			groups[mention.Text] = group
			result.Unresolved = append(result.Unresolved, Unresolved{Name: mention.Text})
		}
		result.Unresolved[group].Mentions = append(result.Unresolved[group].Mentions, spans...)
	}
}

// list keeps an empty list a list in JSON, never null.
func list(values []string) []string {
	if values == nil {
		return []string{}
	}
	return values
}
