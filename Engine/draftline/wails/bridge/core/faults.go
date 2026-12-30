//go:build faultinjection

// The crash and sandbox tests need an engine that misbehaves on demand. These
// operations exist only when the library is built with -tags faultinjection,
// and the tests also check that the shipping library has none of them.

package core

import (
	"context"
	"encoding/json"
	"net"
	"os"
	"time"
)

func init() {
	faults = func(e *Engine) map[string]operation {
		return map[string]operation{
			"fault.panicInWorker": e.panicInWorker,
			"fault.hang":          hang,
			"fault.reach":         reach,
		}
	}
}

// panicInWorker analyses the payload and panics inside one of upstream's own
// worker goroutines, where nothing in this package could recover it.
func (e *Engine) panicInWorker(ctx context.Context, payload json.RawMessage) (any, *Error) {
	var request AnalyzeRequest
	if len(payload) == 0 || decodeStrictly(payload, &request) != nil {
		return nil, fail(CodeInvalidPayload, "the payload has missing or unexpected fields")
	}
	return e.analyzeSnapshot(ctx, request, func() { panic("deliberate panic in a worker") })
}

// hang never answers and ignores cancellation, as a runaway loop would.
func hang(context.Context, json.RawMessage) (any, *Error) {
	for {
		time.Sleep(time.Hour)
	}
}

type reachRequest struct {
	Address string `json:"address"` // host:port that accepts connections
	Host    string `json:"host"`    // a name that resolves
	File    string `json:"file"`    // a file anyone may read
}

type reachResult struct {
	Attempts []attempt `json:"attempts"`
}

type attempt struct {
	Kind    string `json:"kind"`
	Reached bool   `json:"reached"`
	Problem string `json:"problem,omitempty"`
}

// reach tries to leave the process in the ways a leak could: a connection, a
// datagram, a name lookup (which can carry data by itself) and a file.
func reach(_ context.Context, payload json.RawMessage) (any, *Error) {
	var request reachRequest
	if decodeStrictly(payload, &request) != nil {
		return nil, fail(CodeInvalidPayload, "the payload has missing or unexpected fields")
	}
	result := reachResult{}
	try := func(kind string, run func() error) {
		outcome := attempt{Kind: kind}
		if err := run(); err != nil {
			outcome.Problem = err.Error()
		} else {
			outcome.Reached = true
		}
		result.Attempts = append(result.Attempts, outcome)
	}
	dial := func(network string) func() error {
		return func() error {
			connection, err := net.DialTimeout(network, request.Address, 5*time.Second)
			if err != nil {
				return err
			}
			defer connection.Close()
			_, err = connection.Write([]byte("x"))
			return err
		}
	}
	try("tcp", dial("tcp"))
	try("udp", dial("udp"))
	try("lookup", func() error {
		_, err := net.LookupHost(request.Host)
		return err
	})
	try("file", func() error {
		_, err := os.ReadFile(request.File)
		return err
	})
	return result, nil
}
