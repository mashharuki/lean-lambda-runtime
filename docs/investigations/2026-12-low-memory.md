# `failed to create thread` at 512 MiB and below

Status: fix applied, not yet verified on AWS. Date: 2026-12-26.

## Cause (inferred)

Lean 4.37.1 gives each thread a 1 GiB stack on 64-bit systems (`src/runtime/thread.cpp`, `LEAN_DEFAULT_THREAD_STACK_SIZE`, line 29). `pthread_create` failing there raises `failed to create thread` (line 124 area). `LEAN_STACK_SIZE_KB` overrides the size (`set_thread_stack_size_from_env`). The likely link to Lambda is that the kernel refuses a single anonymous mapping much larger than the memory of the microVM. This link is not confirmed.

## Local observations (Docker on an ARM Mac, x86_64 emulation)

- Default image: the runtime process has four mappings of 1 GiB or more. With `LEAN_STACK_SIZE_KB=8192` only one remains, which is not a thread stack (likely the allocator arena).
- Memory limits on the container do not reproduce the abort. `ulimit -v` raises the same message, but emulation inflates the address space, so it does not isolate the cause.
- JSON nested 10,000 to 3,000,000 deep is rejected as `InvalidEvent` with the default, 8 MiB and 64 MiB stacks. None crashed.

## Pending

Deploy at 512 MiB with and without `LEAN_STACK_SIZE_KB` (each deployment needs the owner's approval). Until then keep the documented 768 MiB minimum and 1024 MiB in the samples.

## Issue draft, if AWS still aborts

Title: Runtime aborts with `failed to create thread` at 512 MiB and below

The image aborts at 512 MiB even with `LEAN_STACK_SIZE_KB=8192`. It runs at 768 MiB and above. Workaround: configure at least 768 MiB.
