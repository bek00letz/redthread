package core

import (
	"bytes"
	"context"
	_ "embed"
	"encoding/json"
	"io"
	"slices"
	"strings"
	"sync"
	"unicode/utf8"
)

//go:embed upstream-revision.txt
var upstreamRevision string

// languages the engine's models and word lists cover.
var languages = []string{"en"}

// planned operations are part of the boundary and answer clearly until they
// are built.
var planned = []string{"check", "suggest", "export", "readDraftline", "writeDraftline"}

type operation func(ctx context.Context, payload json.RawMessage) (any, *Error)

// Engine answers requests. It keeps no text between them beyond the parse
// cache inside upstream's lingua package.
type Engine struct {
	operations map[string]operation
	// analysis admits one analysis at a time; it already uses several cores.
	analysis chan struct{}

	mu      sync.Mutex
	running map[string]context.CancelFunc
	// early holds IDs cancelled before their call arrived. The two travel
	// separately, so the order is not guaranteed.
	early []string
}

// maxEarly bounds the early list. IDs cancelled after their call finished end
// up here too, and simply age out.
const maxEarly = 256

// faults adds operations that misbehave on purpose. It is nil unless the
// library is built for the crash tests; see faults.go.
var faults func(*Engine) map[string]operation

// New returns an engine ready to answer requests.
func New() *Engine {
	e := &Engine{analysis: make(chan struct{}, 1), running: map[string]context.CancelFunc{}}
	e.operations = map[string]operation{"info": e.info, "analyze": e.analyze}
	if faults != nil {
		for name, run := range faults(e) {
			e.operations[name] = run
		}
	}
	return e
}

// Call answers one request. It always returns a well-formed Response.
func (e *Engine) Call(input []byte) []byte {
	request, problem := decodeRequest(input)
	response := Response{Protocol: ProtocolVersion, ID: request.ID}
	if problem == nil {
		response.Result, problem = e.run(request)
	}
	if problem != nil {
		response.Result, response.Error = nil, problem
	}
	return encode(response)
}

// Cancel stops the request with this ID, or marks it to stop on arrival.
func (e *Engine) Cancel(id string) {
	e.mu.Lock()
	defer e.mu.Unlock()
	if cancel, ok := e.running[id]; ok {
		cancel()
		return
	}
	if len(e.early) == maxEarly {
		e.early = slices.Delete(e.early, 0, 1)
	}
	e.early = append(e.early, id)
}

func (e *Engine) run(request Request) (any, *Error) {
	run, ok := e.operations[request.Operation]
	if !ok {
		if slices.Contains(planned, request.Operation) {
			return nil, fail(CodeNotSupportedYet, "this engine does not support that operation yet")
		}
		return nil, fail(CodeUnknownOperation, "there is no such operation")
	}
	ctx, done, problem := e.begin(request.ID)
	if problem != nil {
		return nil, problem
	}
	defer done()
	return run(ctx, request.Payload)
}

func (e *Engine) begin(id string) (context.Context, func(), *Error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	if index := slices.Index(e.early, id); index >= 0 {
		e.early = slices.Delete(e.early, index, index+1)
		return nil, nil, cancelled()
	}
	if _, duplicate := e.running[id]; duplicate {
		return nil, nil, fail(CodeMalformed, "a request with this ID is already running")
	}
	ctx, cancel := context.WithCancel(context.Background())
	e.running[id] = cancel
	return ctx, func() {
		cancel()
		e.mu.Lock()
		delete(e.running, id)
		e.mu.Unlock()
	}, nil
}

func (e *Engine) info(context.Context, json.RawMessage) (any, *Error) {
	operations := make([]string, 0, len(e.operations))
	for name := range e.operations {
		operations = append(operations, name)
	}
	slices.Sort(operations)
	return Info{
		Engine:         "draftline",
		EngineRevision: strings.TrimSpace(upstreamRevision),
		Protocol:       ProtocolVersion,
		Operations:     operations,
		Languages:      languages,
	}, nil
}

func cancelled() *Error { return fail(CodeCancelled, "the request was cancelled") }

func decodeRequest(input []byte) (Request, *Error) {
	var request Request
	if len(input) > MaxRequestBytes {
		return request, fail(CodeTooLarge, "the request is too large")
	}
	// Go replaces invalid UTF-8 without saying so, which would move every
	// position after it.
	if !utf8.Valid(input) {
		return request, fail(CodeMalformed, "the request is not valid UTF-8")
	}
	// Read the version on its own first: another version may have fields this
	// one has never heard of, and "wrong version" is the useful answer.
	var version struct {
		Protocol *int   `json:"protocol"`
		ID       string `json:"id"`
	}
	if json.Unmarshal(input, &version) != nil {
		return request, fail(CodeMalformed, "the request is not a JSON object of the expected shape")
	}
	request.ID = version.ID
	if version.Protocol == nil {
		return request, fail(CodeMalformed, "the request has no protocol version")
	}
	if *version.Protocol != ProtocolVersion {
		return request, fail(CodeUnsupportedProtocol, "the request uses a different protocol version")
	}
	if decodeStrictly(input, &request) != nil {
		return Request{ID: version.ID}, fail(CodeMalformed, "the request has missing or unexpected fields")
	}
	if request.ID == "" {
		return request, fail(CodeMalformed, "the request has no ID")
	}
	return request, nil
}

// decodeStrictly refuses fields it does not know. Go's own message can quote
// the input, so callers replace it.
func decodeStrictly(input []byte, target any) error {
	decoder := json.NewDecoder(bytes.NewReader(input))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(target); err != nil {
		return err
	}
	if _, err := decoder.Token(); err != io.EOF {
		return errTrailing
	}
	return nil
}

var errTrailing = fail(CodeMalformed, "there is more after the request")

func encode(response Response) []byte {
	var buffer bytes.Buffer
	encoder := json.NewEncoder(&buffer)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(response); err != nil {
		// Only a result with an unsupported type or a non-finite number gets
		// here, and an error response has neither.
		buffer.Reset()
		response.Result, response.Error = nil, fail(CodeInternal, "the result could not be written")
		_ = encoder.Encode(response)
	}
	return bytes.TrimRight(buffer.Bytes(), "\n")
}
