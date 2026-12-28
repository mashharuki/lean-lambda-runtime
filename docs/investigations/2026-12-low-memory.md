# `failed to create thread` at 512 MiB and below

Status: fix verified on AWS on 2026-12-27. Date: 2026-12-26.

## Cause (inferred)

Lean 4.37.1 gives each thread a 1 GiB stack on 64-bit systems (`src/runtime/thread.cpp`, `LEAN_DEFAULT_THREAD_STACK_SIZE`, line 29). `pthread_create` failing there raises `failed to create thread` (line 124 area). `LEAN_STACK_SIZE_KB` overrides the size (`set_thread_stack_size_from_env`). The likely link to Lambda is that the kernel refuses a single anonymous mapping much larger than the memory of the microVM. This link is not confirmed.

## Local observations (Docker on an ARM Mac, x86_64 emulation)

- Default image: the runtime process has four mappings of 1 GiB or more. With `LEAN_STACK_SIZE_KB=8192` only one remains, which is not a thread stack (likely the allocator arena).
- Memory limits on the container do not reproduce the abort. `ulimit -v` raises the same message, but emulation inflates the address space, so it does not isolate the cause.
- JSON nested 10,000 to 3,000,000 deep is rejected as `InvalidEvent` with the default, 8 MiB and 64 MiB stacks. None crashed.

## Verified on AWS (2026-12-27)

`scripts/aws-bench.py` against the hello-world container image, ap-northeast-1, x86_64, 20 cold starts and 50 warm invocations per setting. Raw samples: `2026-12-bench-ap-northeast-1.json`. Times are p50 / p90 in ms.

| Setting | Memory MiB | Init | Warm duration | Max memory MB |
|---|---|---|---|---|
| `LEAN_STACK_SIZE_KB=8192` | 128 | 297.2 / 344.9 | 148.27 / 176.14 | 96 |
| `LEAN_STACK_SIZE_KB=8192` | 256 | 292.2 / 322.7 | 57.51 / 66.61 | 96 |
| `LEAN_STACK_SIZE_KB=8192` | 512 | 310.9 / 359.0 | 25.24 / 30.26 | 102 |
| `LEAN_STACK_SIZE_KB=8192` | 1024 | 305.1 / 322.9 | 12.59 / 17.01 | 102 |
| 1 GiB (Lean default) | 128, 256, 512 | fails (`Runtime.ExitError`) | - | - |
| 1 GiB (Lean default) | 1024 | 315.5 / 358.5 | 13.36 / 17.36 | 102 |
| Python 3.13 zip | 128 to 1024 | about 80 to 83 | 1.31 to 1.48 p50 | 32 |

- With the fix the image runs at 128 MiB. Without it, it fails at 512 MiB and below.
- The Python init time is not a like-for-like comparison: it is a zip on a managed runtime, and Lean is a container image.
- Warm duration falls as memory (and with it CPU) rises, so it is CPU bound. The suspected cost is starting a curl process for each Runtime API call. This is not measured.
- Not covered: other regions, ARM64. Large events at 128 MiB are in `2026-12-warm-duration.md`.
