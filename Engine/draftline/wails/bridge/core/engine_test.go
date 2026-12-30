package core

import (
	"encoding/json"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestInfo(t *testing.T) {
	got := send(t, New(), []byte(`{"protocol":1,"id":"a","operation":"info"}`))
	var info Info
	if err := json.Unmarshal(got.Result, &info); err != nil {
		t.Fatal(err)
	}
	if got.ID != "a" || info.Protocol != ProtocolVersion || len(info.EngineRevision) != 40 {
		t.Errorf("unexpected info: %+v", info)
	}
	if !slices.Contains(info.Operations, "info") || !slices.Contains(info.Operations, "analyze") {
		t.Errorf("operations are missing: %v", info.Operations)
	}
}

func TestPlannedOperationsSaySo(t *testing.T) {
	for _, operation := range planned {
		got := send(t, New(), request(t, "a", operation, map[string]string{}))
		if got.Error == nil || got.Error.Code != CodeNotSupportedYet {
			t.Errorf("%s: got %v", operation, got.Error)
		}
	}
}

func TestMalformedRequests(t *testing.T) {
	private := "Wrenhaven"
	cases := map[string]struct {
		input string
		code  ErrorCode
	}{
		"nothing":            {"", CodeMalformed},
		"null":               {"null", CodeMalformed},
		"a list":             {"[]", CodeMalformed},
		"half an object":     {`{"protocol":1,"id":"` + private, CodeMalformed},
		"text":               {private, CodeMalformed},
		"invalid UTF-8":      {"{\"protocol\":1,\"id\":\"a\",\"operation\":\"info\xff\"}", CodeMalformed},
		"no version":         {`{"id":"a","operation":"info"}`, CodeMalformed},
		"no ID":              {`{"protocol":1,"operation":"info"}`, CodeMalformed},
		"a future version":   {`{"protocol":2,"id":"a","operation":"info","novelty":true}`, CodeUnsupportedProtocol},
		"an unknown field":   {`{"protocol":1,"id":"a","operation":"info","filePath":"/` + private + `"}`, CodeMalformed},
		"two requests":       {`{"protocol":1,"id":"a","operation":"info"}{}`, CodeMalformed},
		"unknown operation":  {`{"protocol":1,"id":"a","operation":"` + private + `"}`, CodeUnknownOperation},
		"a missing payload":  {`{"protocol":1,"id":"a","operation":"analyze"}`, CodeInvalidPayload},
		"a wrong payload":    {`{"protocol":1,"id":"a","operation":"analyze","payload":"` + private + `"}`, CodeInvalidPayload},
		"a file path":        {`{"protocol":1,"id":"a","operation":"analyze","payload":{"path":"/` + private + `"}}`, CodeInvalidPayload},
		"an empty snapshot":  {`{"protocol":1,"id":"a","operation":"analyze","payload":{}}`, CodeInvalidPayload},
		"a deliberate fault": {`{"protocol":1,"id":"a","operation":"fault.hang"}`, CodeUnknownOperation},
	}
	for name, test := range cases {
		t.Run(name, func(t *testing.T) {
			got := send(t, New(), []byte(test.input))
			if got.Error == nil || got.Error.Code != test.code {
				t.Fatalf("got %v, want %s", got.Error, test.code)
			}
			if strings.Contains(got.Error.Message, private) {
				t.Error("the message repeats the author's text")
			}
		})
	}
}

func TestInvalidSnapshots(t *testing.T) {
	cases := map[string]func(*Snapshot){
		"no project":           func(s *Snapshot) { s.ProjectID = "" },
		"no scope":             func(s *Snapshot) { s.ScopeID = "" },
		"no language":          func(s *Snapshot) { s.Language = "" },
		"no section ID":        func(s *Snapshot) { s.Sections[0].ID = "" },
		"unknown role":         func(s *Snapshot) { s.Sections[0].Role = "chapter" },
		"section ID repeated":  func(s *Snapshot) { s.Sections = append(s.Sections, Section{ID: "section", Role: RoleStory}) },
		"no block ID":          func(s *Snapshot) { s.Sections[0].Blocks[0].ID = "" },
		"block ID repeated":    func(s *Snapshot) { s.Sections[0].Blocks[1].ID = "b0" },
		"a block with no kind": func(s *Snapshot) { s.Sections[0].Blocks[0].Kind = "" },
	}
	for name, spoil := range cases {
		t.Run(name, func(t *testing.T) {
			snapshot := paragraphs("One.", "Two.")
			spoil(&snapshot)
			got := send(t, New(), request(t, "a", "analyze", AnalyzeRequest{Snapshot: snapshot}))
			if got.Error == nil || got.Error.Code != CodeInvalidPayload {
				t.Fatalf("got %v", got.Error)
			}
		})
	}
}

func TestTooLarge(t *testing.T) {
	got := send(t, New(), make([]byte, MaxRequestBytes+1))
	if got.Error == nil || got.Error.Code != CodeTooLarge {
		t.Fatalf("got %v", got.Error)
	}
}

func TestCancelBeforeTheRequestArrives(t *testing.T) {
	engine := New()
	engine.Cancel("a")
	input := request(t, "a", "analyze", AnalyzeRequest{Snapshot: paragraphs("One.")})
	if got := send(t, engine, input); got.Error == nil || got.Error.Code != CodeCancelled {
		t.Fatalf("got %v", got.Error)
	}
	// The mark is used up, and other requests never saw it.
	if got := send(t, engine, input); got.Error != nil {
		t.Fatalf("got %v", got.Error)
	}
}

func TestEarlyCancelsAreBounded(t *testing.T) {
	engine := New()
	for index := range 10 * maxEarly {
		engine.Cancel(fmt.Sprint(index))
	}
	if len(engine.early) != maxEarly {
		t.Fatalf("%d cancelled IDs are remembered", len(engine.early))
	}
}

// waitUntilRunning returns once the engine has taken on a request.
func waitUntilRunning(t *testing.T, engine *Engine, id string) {
	t.Helper()
	for deadline := time.Now().Add(time.Minute); time.Now().Before(deadline); time.Sleep(time.Millisecond) {
		engine.mu.Lock()
		_, running := engine.running[id]
		engine.mu.Unlock()
		if running {
			return
		}
	}
	t.Fatal("the request never started")
}

func TestCancelWhileRunningAndWhileWaiting(t *testing.T) {
	engine := New()
	input := AnalyzeRequest{Snapshot: novel(t)}
	answers := map[string]chan []byte{"running": make(chan []byte, 1), "waiting": make(chan []byte, 1)}
	for _, id := range []string{"running", "waiting"} {
		data := request(t, id, "analyze", input)
		go func() { answers[id] <- engine.Call(data) }()
		waitUntilRunning(t, engine, id)
	}
	for _, id := range []string{"waiting", "running"} {
		engine.Cancel(id)
		select {
		case output := <-answers[id]:
			if got := read(t, output); got.Error == nil || got.Error.Code != CodeCancelled {
				t.Fatalf("%s: got %v", id, got.Error)
			}
		case <-time.After(5 * time.Minute):
			t.Fatalf("%s did not stop", id)
		}
	}
	// The engine is free again.
	if got := send(t, engine, request(t, "next", "analyze", AnalyzeRequest{Snapshot: paragraphs("One.")})); got.Error != nil {
		t.Fatal(got.Error)
	}
}
