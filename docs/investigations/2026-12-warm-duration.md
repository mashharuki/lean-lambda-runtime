# Warm duration is far above Python

Status: transport replaced and verified on AWS on 2026-12-28. Date: 2026-12-27.

## On AWS

Warm p50 from `2026-12-low-memory.md`, multiplied by the CPU share of each memory size (memory / 1769 vCPU), gives about 10.7, 8.3, 7.3 and 7.3 ms of CPU at 128, 256, 512 and 1024 MiB. This is an estimate that treats the whole duration as CPU time.

## curl in the Lambda base image

`public.ecr.aws/lambda/provided:al2023`, arm64 native on an ARM Mac, `--cpus=1`, curl 8.21.0, local mock server, 500 requests, three rounds. The arguments match `curlTransport` for GET and POST.

| Case | CPU ms per request |
|---|---|
| empty process (`/usr/bin/true`) | 0.5 to 0.7 |
| `curl --version` | 1.9 to 2.1 |
| GET, one process each | 2.7 to 3.6 |
| POST, one process each (includes a shell pipe) | 4.1 to 4.5 |
| GET, one process and a reused connection | 0.06 |

One invocation starts one POST and one GET process: about 7 to 8 ms of CPU. That is close to the AWS estimate, so starting curl is very likely most of the warm duration. The CPUs differ, and the Lean process itself was not profiled. Only replacing the transport and measuring again on AWS will confirm it.

## After replacing the transport (local, 2026-12-27)

`AwsLambda.Wire` and `socketTransport` replaced curl. Trial client, same container setup: 0.47 to 0.58 ms of CPU for one GET and one POST.

`make rie` sends a 6 MiB event under a 256 MiB container limit. Peak container memory, four runs each, x86_64 emulation:

| Build | Peak MB (10^6 bytes) |
|---|---|
| curl transport | 174 to 190 |
| Lean client | 213 to 229 |
| Lean client with fewer copies | 206 to 217 |

The Lean client uses about 30 MB more for a large event. The cause of the rest is not identified. On AWS the extra memory did not appear (see below).

## On AWS with the Lean client (2026-12-28)

Commit `f1994ae`, ap-northeast-1, x86_64, `LEAN_STACK_SIZE_KB=8192`. Times are p50 / p90 in ms.

Small event, `scripts/aws-bench.py` (20 cold starts, 50 warm invocations). Raw samples: `2026-12-bench-ap-northeast-1-lean-client.json`. The curl column is the warm p50 from `2026-12-low-memory.md`, measured on 2026-12-27.

| Memory MiB | Warm, curl p50 | Warm, Lean client | Init, Lean client | Max memory MB | Python 3.13 warm |
|---|---|---|---|---|---|
| 128 | 148.27 | 1.64 / 11.06 | 281.2 / 334.0 | 87 | 1.43 / 1.57 |
| 256 | 57.51 | 1.39 / 1.52 | 280.4 / 311.0 | 87 | 1.50 / 2.07 |
| 512 | 25.24 | 1.59 / 1.78 | 287.9 / 365.3 | 95 | 1.46 / 1.63 |
| 1024 | 12.59 | 1.60 / 1.80 | 276.0 / 327.4 | 95 | 1.42 / 1.51 |

Large event at 128 MiB (the hello handler echoes the string back; 5 environments of 5 invocations for each size). curl is `main` deployed to the same stack on the same day. Raw samples: `2026-12-bench-large-events.json`.

| Event | curl warm | Lean client warm | curl max MB | Lean client max MB |
|---|---|---|---|---|
| 1 MB | 540.07 / 567.42 | 357.15 / 378.28 | 104 | 106 |
| 6 MB | 2428.93 / 2506.18 | 2913.40 / 3021.72 | 104 | 103 |

- All 100 large invocations succeeded with the expected response length.
- At 6 MB the Lean client is about 20% slower than curl. The cause is the receive buffer (next section).

## Why 6 MB events were slower: the 64 KiB receive buffer (2026-12-28)

`socketTransport` reads with `recv? 65536`, so a 6 MB event takes about 93 reads on Lambda (9 with a 1 MiB buffer). Each read is a round trip through `Std.Async`. The likely cost is waking tasks across threads for every read; this part was not profiled.

Five variants were deployed side by side with temporary timing probes and invoked in rotating order (5 environments of 6 invocations each). Warm duration p50 in ms. Raw samples: `2026-12-bench-receive-buffer.json`.

| Variant | 128 MiB, 6 MB | 128 MiB, 1 MB | 1024 MiB, 6 MB |
|---|---|---|---|
| curl (`main`) | 2373 | 551 | 292 |
| Lean client (`f1994ae`) | 3081 | 374 | 304 |
| + preallocate the chunk | 2926 | 362 | 306 |
| + 1 MiB receive buffer | 1988 | 327 | 246 |
| + both | 1966 | 324 | 242 |

Receiving the 6 MB body at 128 MiB (first byte to last, from the probes): curl 55 ms, Lean client 1284 ms, with 1 MiB reads 241 ms. CPU time of the whole GET fell from 95 to 38 ms. The other phases are about the same for all Lean variants.

- Replacing 64 KiB with 1 MiB is enough to make the Lean client faster than curl at every size measured.
- Preallocating in `Wire.readChunked` changes the time little (about 5% at 128 MiB). On its own it lowered the max memory at 1024 MiB from 168 to 142 MB, but not together with the 1 MiB buffer (next section). The Lambda emulator sends a large event as one HTTP chunk, and `readChunked` grows its buffer by doubling.
- On a local arm64 machine with a whole CPU, the receive phase differs (about 20 ms against 3 ms) but the total does not, which is why the first local measurements missed it.
- Not measured: buffer sizes other than 64 KiB and 1 MiB.

Both changes are applied in `lean/AwsLambda`. Small events (100 B and 10 KB) on local arm64, with a whole CPU and with 0.072 CPU for 100 B, showed no slowdown from the 1 MiB reads.

## The merged code on AWS (2026-12-28)

`main` at `1836df6`, without timing probes, on the same stack setup. Times are p50 / p90 in ms.

Small event, `scripts/aws-bench.py`. Raw samples: `2026-12-bench-main-small.json`.

| Memory MiB | Warm, Lean | Init, Lean | Max memory MB | Python 3.13 warm |
|---|---|---|---|---|
| 128 | 1.61 / 8.46 | 267.1 / 322.0 | 87 | 1.44 / 1.54 |
| 256 | 1.57 / 1.71 | 263.8 / 295.1 | 87 | 1.41 / 1.47 |
| 512 | 1.56 / 1.76 | 253.5 / 279.2 | 95 | 1.48 / 1.60 |
| 1024 | 1.61 / 1.82 | 268.2 / 300.4 | 95 | 1.51 / 1.69 |

With the 1 GiB default stack the function still fails to start from 128 to 512 MiB.

Large event (25 invocations for each row, 5 of them cold; all succeeded with the expected response length). Raw samples: `2026-12-bench-main-large.json`.

| Memory MiB | Event | Warm | Max memory MB |
|---|---|---|---|
| 128 | 1 MB | 314.26 / 331.09 | 100 |
| 128 | 6 MB | 1888.29 / 1987.63 | 104 |
| 1024 | 1 MB | 38.95 / 49.92 | 139 |
| 1024 | 6 MB | 232.17 / 247.29 | 174 |

At 1024 MiB and 6 MB the max memory (174 MB) is above the earlier curl (157 MB) and `f1994ae` (168 MB) runs. The cause is not identified.
