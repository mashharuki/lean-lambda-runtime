# Speak HTTP from Lean over one TCP connection

Accepted 2026-12-27. Replaces [ADR 0001](0001-http.md).

Starting a curl process for each Runtime API call cost about 3 to 4 ms of CPU, two per invocation, which was close to the whole warm duration measured on Lambda. A trial client on `Std.Async.TCP` used about 0.5 ms for both requests.

- `AwsLambda.Wire` reads one HTTP/1.x response and is independent of the socket.
- Each POST opens a new connection and the next poll reuses it, so a connection that idled while the handler ran is never used and no request is sent again.
- A poll has no time limit. A POST is limited to 15 seconds.
- The client supports only what the Runtime API needs: no TLS, proxies or redirects.

Rejected: a client written in C, which would add code outside Lean, and a libcurl binding, which would add a build dependency. On Lambda (2026-12-28) the warm p50 of a small event fell from 12.6-148 ms to 1.4-1.6 ms between 128 and 1024 MiB. Reads of 1 MiB are needed to keep large events fast.
