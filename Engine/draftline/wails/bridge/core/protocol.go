// Package core answers the engine's requests: versioned JSON in, versioned
// JSON out. It takes text and returns findings. It has no operation that
// accepts a file path, a key or an address, and the shipping library links no
// networking code (Engine/check-linked-modules.sh holds it to that).
package core

import "encoding/json"

// ProtocolVersion changes whenever a request or response changes shape. Both
// sides ship together, so any other version is refused rather than guessed at.
const ProtocolVersion = 1

// MaxRequestBytes bounds one request. A long novel is about 1 MB of text.
const MaxRequestBytes = 64 << 20

// Request is the envelope around every operation.
type Request struct {
	Protocol  int             `json:"protocol"`
	ID        string          `json:"id"`
	Operation string          `json:"operation"`
	Payload   json.RawMessage `json:"payload,omitempty"`
}

// Response carries a result or an error, never both.
type Response struct {
	Protocol int    `json:"protocol"`
	ID       string `json:"id"`
	Result   any    `json:"result,omitempty"`
	Error    *Error `json:"error,omitempty"`
}

// ErrorCode is what a caller acts on; the message is for logs.
type ErrorCode string

const (
	CodeMalformed           ErrorCode = "malformed"
	CodeTooLarge            ErrorCode = "tooLarge"
	CodeUnsupportedProtocol ErrorCode = "unsupportedProtocol"
	CodeUnknownOperation    ErrorCode = "unknownOperation"
	CodeNotSupportedYet     ErrorCode = "notSupportedYet"
	CodeInvalidPayload      ErrorCode = "invalidPayload"
	CodeCancelled           ErrorCode = "cancelled"
	CodeInternal            ErrorCode = "internal"
)

// Error never contains text from the request, so it is always safe to log.
type Error struct {
	Code    ErrorCode `json:"code"`
	Message string    `json:"message"`
}

func (e *Error) Error() string { return string(e.Code) + ": " + e.Message }

func fail(code ErrorCode, message string) *Error { return &Error{Code: code, Message: message} }

// Info describes the engine.
type Info struct {
	Engine         string   `json:"engine"`
	EngineRevision string   `json:"engineRevision"`
	Protocol       int      `json:"protocol"`
	Operations     []string `json:"operations"`
	Languages      []string `json:"languages"`
}

// Snapshot is the text of one story world at one moment. Pieces that do not
// share a world are analysed separately, so two people called Anna in two
// unrelated stories never meet.
type Snapshot struct {
	ProjectID string    `json:"projectID"`
	ScopeID   string    `json:"scopeID"`
	Revision  int64     `json:"revision"`
	Language  string    `json:"language"`
	Sections  []Section `json:"sections"`
}

// Section is a chapter, a piece in a collection, or any other division.
type Section struct {
	ID     string  `json:"id"`
	Role   string  `json:"role"`
	Blocks []Block `json:"blocks"`
}

// The roles the engine needs to tell apart. Deciding from a section's title,
// as upstream does, would drop a chapter that happens to be called "Index".
const (
	RoleStory  = "story"  // read
	RoleMatter = "matter" // title page, contents, acknowledgements: not read
)

// Block is one paragraph-sized element.
type Block struct {
	ID       string `json:"id"`
	SceneID  string `json:"sceneID,omitempty"`
	Kind     string `json:"kind"`
	Language string `json:"language,omitempty"`
	Text     string `json:"text"`
}

// Decisions are the author's, stated by name so they survive every edit.
type Decisions struct {
	SamePerson []NamePair `json:"samePerson,omitempty"`
	Accepted   []string   `json:"accepted,omitempty"`
	Rejected   []string   `json:"rejected,omitempty"`
}

// NamePair says two names belong to one person.
type NamePair struct {
	First  string `json:"first"`
	Second string `json:"second"`
}

// AnalyzeRequest is the payload of "analyze".
type AnalyzeRequest struct {
	Snapshot  Snapshot  `json:"snapshot"`
	Decisions Decisions `json:"decisions"`
}

// Span locates text in one block. Start16 and Length16 count UTF-16 units in
// the block's own text, as Apple's text system does. Quote is that text,
// exactly: when it no longer matches, the finding is out of date.
type Span struct {
	SectionID string `json:"sectionID"`
	BlockID   string `json:"blockID"`
	Start16   int    `json:"start16"`
	Length16  int    `json:"length16"`
	Quote     string `json:"quote"`
}

// Analysis is the result of "analyze". IDs link findings inside one result and
// mean nothing in the next one.
type Analysis struct {
	ProjectID string   `json:"projectID"`
	ScopeID   string   `json:"scopeID"`
	Revision  int64    `json:"revision"`
	People    []Entity `json:"people"`
	Places    []Entity `json:"places"`
	Others    []Entity `json:"others"`

	// Unresolved holds names that fit more than one person, such as a surname
	// a family shares. The engine will not guess, and the author can say.
	Unresolved []Unresolved `json:"unresolved"`

	Facts    []Fact     `json:"facts"`
	Dialogue []Dialogue `json:"dialogue"`
	Events   []Event    `json:"events"`

	// EventsTruncated says upstream stopped at its limit of 50,000 events.
	EventsTruncated bool `json:"eventsTruncated"`

	Warnings []Warning `json:"warnings"`
	Skipped  []Skipped `json:"skipped"`
}

// Entity is a person, a place, or something the engine could not place.
type Entity struct {
	ID         string   `json:"id"`
	Kind       string   `json:"kind"` // person, place, organization, object, unknown
	Name       string   `json:"name"`
	Aliases    []string `json:"aliases"`
	Titles     []string `json:"titles"`
	Status     string   `json:"status"` // accepted, review
	Confidence float64  `json:"confidence"`
	Mentions   []Span   `json:"mentions"`
}

// Unresolved is a name whose owner the engine could not settle.
type Unresolved struct {
	Name     string `json:"name"`
	Mentions []Span `json:"mentions"`
}

// Fact is one statement the text supports, with the rule that found it.
type Fact struct {
	ID         string   `json:"id"`
	Kind       string   `json:"kind"`
	Subjects   []string `json:"subjects"`
	Value      string   `json:"value,omitempty"`
	Qualifier  string   `json:"qualifier,omitempty"`
	Confidence float64  `json:"confidence"`
	Rule       string   `json:"rule,omitempty"`
	Spans      []Span   `json:"spans"`
}

// Dialogue is a stretch of quoted speech. Speaker is empty when unknown.
type Dialogue struct {
	ID         string  `json:"id"`
	Speaker    string  `json:"speaker,omitempty"`
	Confidence float64 `json:"confidence"`
	Rule       string  `json:"rule"`
	Spans      []Span  `json:"spans"`
}

// Event is a sentence in which something happens, is learned, or is dated.
type Event struct {
	ID         string   `json:"id"`
	Kind       string   `json:"kind"`
	People     []string `json:"people"`
	Times      []string `json:"times"`
	Confidence float64  `json:"confidence"`
	Spans      []Span   `json:"spans"`
}

// Warning is a question worth asking. It carries no wording: what the author
// reads is written by the app.
type Warning struct {
	ID         string   `json:"id"`
	Kind       string   `json:"kind"`
	Category   string   `json:"category"`
	Severity   string   `json:"severity"` // review, info
	People     []string `json:"people"`
	Confidence float64  `json:"confidence"`
	Spans      []Span   `json:"spans"`
}

// Skipped names text that was not read, and why. Nothing is left out silently.
type Skipped struct {
	SectionID string `json:"sectionID"`
	BlockID   string `json:"blockID,omitempty"`
	Reason    string `json:"reason"`
}

// Why a section or block was not read.
const (
	SkippedMatter   = "matter"   // front or back matter
	SkippedElement  = "element"  // a heading, cue or other structural element
	SkippedLanguage = "language" // a language the engine cannot read
	SkippedKind     = "kind"     // an element this version does not know
)
