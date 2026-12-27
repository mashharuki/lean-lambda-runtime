# Warm duration is far above Python

Status: cause identified from a local measurement, no change yet. Date: 2026-12-27.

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

The Lean client uses about 30 MB more for a large event. The cause of the rest is not identified. Warm duration and memory with the new client are not yet measured on AWS.
