// The whole boundary between the app and the engine.
//
// Requests and responses are versioned JSON, described in bridge/README.md.
// Every function is safe to call from any thread.

#ifndef ENGINE_H
#define ENGINE_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Runs one request and blocks until it is answered. The request is only read
// during the call. Returns a buffer of *response_length bytes that the caller
// must pass to engine_free. Never returns NULL.
void *engine_call(void *request, size_t request_length, size_t *response_length);

// Asks the request with this ID to stop. It may be running, not started yet,
// or already finished. Returns at once; engine_call returns when it stops.
void engine_cancel(char *request_id);

// Releases a buffer returned by engine_call. NULL is allowed.
void engine_free(void *response);

#ifdef __cplusplus
}
#endif

#endif
