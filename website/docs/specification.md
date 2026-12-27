# Invocation specification

Initialization obtains a trusted HTTP authority and prepares the handler. A preparation failure reports init/error once if the authority is usable. An unavailable endpoint or a polling failure ends the process. A successful poll needs one safe request ID. Once identified, invalid metadata, invalid JSON, type errors and catchable handler failures produce an invocation error. Successful serialization produces a response. Only an accepted terminal POST permits another poll. A failed POST ends the process because the peer may already have accepted it.

When a poll carries `Lambda-Runtime-Invocation-Id`, the terminal POST returns it in the same header. A missing, duplicated or unsafe value (empty, over 256 characters or outside visible ASCII) is left out. The pure transition model does not cover this header. The `stepWith` theorems below cover the report that carries it.

The pure transition relation in `lean/AwsLambda/Verification` describes initialization, polling, processing, responding (success or error), acknowledgement, failure and termination. Its ID preservation theorem concerns a transition from processing to responding. An assumption is that the processing state carries the ID supplied by the poll. The relation models one sequential worker. The kernel checks the theorem independently of tests. The IO loop follows the same sequencing by construction and tests exercise its traces. A refinement proof linking the IO program to this transition model remains open. The properties in the next section are stated about the running code instead.

Liveness, network delivery, distributed exactly-once processing and correctness of user handlers are outside the theorem. Trust boundaries include Lean's kernel and compiler, generated C, POSIX environment operations, libuv, the OS, the configured AWS endpoint, and AWS orchestration.

The second checked theorem rules out a direct initializing-to-processing transition. Both proofs use constructor elimination. For the transition model, history-level uniqueness, exclusive success/error outcomes, acquisition before actual handler execution, IO refinement and eventual recovery are future proof obligations. Acknowledgement leads back to waiting in the model. The integration test demonstrates recovery on the sequence valid, invalid, valid.

## Properties of the running step

`Lambda.step` runs `stepWith` with `IO` effects. `lean/AwsLambda/Verification/Step` proves the following about the same function with effects that record what happens:

| Theorem | Property |
| --- | --- |
| `postsExactlyOnce` | A usable request ID gets exactly one POST attempt, addressed to that ID. A failed attempt surfaces its error without another one. |
| `unusableIdDoesNothing` | A missing, duplicated or unsafe request ID fails the step with no POST, trace update or handler call. |
| `rejectedEventsSkipHandler` | Oversized events and invalid metadata never reach the handler. |
| `oversizedResponseBecomesError` | A response over the limit is reported as `ResponseTooLarge`. |
| `safeIdCharacters`, `echoableIdCharacters` | Accepted request IDs contain no `/ . ? #`, CR or LF. Echoed invocation IDs contain no CR or LF. |
| `onePostPerPoll` | Over any finite run of usable polls, the POSTs are one report per poll, in order. |

The handler and the trace update are modeled as functions that return. The handler decodes and runs inside `dispatch`, which turns catchable failures into an error outcome; `dispatch` itself is covered by tests. The theorems cover attempts made by this code, not delivery over the network. The unbounded `repeat` in `serve`, `socketTransport`, `Wire.readResponse`, `RuntimeApi.ofAuthority` and JSON parsing are outside these statements. The proofs depend on Lean's standard axioms `propext`, `Classical.choice` and `Quot.sound`, and on no others.

## Limits

The event limit is 6,291,456 bytes inclusive, counted before UTF-8 and JSON decoding. An oversized event with valid metadata produces EventTooLarge. An oversized POST acknowledgement is a fatal transport error. The response limit is 6,291,456 bytes inclusive, counted on the compact UTF-8 JSON. A larger result produces the invocation error ResponseTooLarge and the worker continues. The byte limit bounds input buffering. JSON parsing and application allocations have separate memory requirements.
