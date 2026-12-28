# Architecture

A Lake library supplies the loop. The hello executable links a single application handler at build time. Lambda starts that executable as /var/runtime/bootstrap. Its entry point calls Lambda.run. Applications needing warm-state initialization or metadata call Lambda.runWithInit, supplying an IO action that returns a context-aware handler.

| Component | Responsibility |
| --- | --- |
| Runtime | Prepare once, poll serially and connect `stepWith` to IO effects |
| Step | Classify a poll, update tracing, dispatch and send one report, over abstract effects |
| RuntimeApi | Validate the configured authority, build versioned endpoints, check 200/202 status |
| Context | Decode fresh metadata and validate the request ID before path construction |
| Handler | Decode JSON, invoke typed IO, produce a response or a redacted error |
| Http | Inject a transport function; send requests over TCP, a new connection for each POST |
| Wire | Read one HTTP/1.x response: Content-Length, chunked or until close, with size limits |
| Verification/Lifecycle | Describe permitted transitions and prove properties of that relation |
| Verification/Step | Prove properties of `stepWith`, the code the runtime executes |

Lean reserves 1 GiB of stack for each thread it starts on 64-bit systems. The image sets `LEAN_STACK_SIZE_KB=8192`. A handler with deep recursion can raise it through the function environment.

The process may be reused between calls. A user handler can capture resources in the preparation closure. The POSIX trace binding changes process-wide state, so background work that outlives a handler may observe a later trace. Deadline metadata is available to the handler. Lambda enforces the execution timeout.

The error envelope contains a static error type and message. The terminal POST occurs outside the handler exception boundary. A lost acknowledgement cannot trigger a second POST from this worker. The service may redeliver an event under its own retry policy.

The build uses `lakefile.lean` to compile and link the POSIX binding as a library dependency. The public entry point matches the proposed API. The production image uses a pinned AWS base digest and SHA-256-checked Lean distribution. Its final stage contains the native bootstrap and the base image's RIE and curl; the runtime does not call curl. The Linux build checks execute permission and dynamic library resolution.
