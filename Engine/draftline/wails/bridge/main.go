// Command bridge is the engine built as a C static library
// (go build -buildmode=c-archive). It holds the three C functions and nothing
// else; everything they do lives in bridge/core, where it can be tested
// without C.
//
// A panic is deliberately not recovered here. The engine parses text in worker
// goroutines this code cannot guard, so a crash has to be survivable by the
// app in any case, and one path for every crash is easier to trust than two.
// The library therefore runs in a process of its own.
package main

/*
#cgo CFLAGS: -I${SRCDIR}/include
#include <stdlib.h>
#include "engine.h"
*/
import "C"

import (
	"unsafe"

	"draftline/bridge/core"
)

var engine = core.New()

//export engine_call
func engine_call(request unsafe.Pointer, requestLength C.size_t, responseLength *C.size_t) unsafe.Pointer {
	var input []byte
	if request != nil && requestLength > 0 {
		input = unsafe.Slice((*byte)(request), int(requestLength))
	}
	output := engine.Call(input)
	if responseLength != nil {
		*responseLength = C.size_t(len(output))
	}
	return C.CBytes(output)
}

//export engine_cancel
func engine_cancel(requestID *C.char) {
	if requestID != nil {
		engine.Cancel(C.GoString(requestID))
	}
}

//export engine_free
func engine_free(response unsafe.Pointer) {
	C.free(response)
}

func main() {}
