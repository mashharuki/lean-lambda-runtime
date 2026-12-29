# Research notes — 2026-12-09

## Runtime contract

An executable named bootstrap starts from the ZIP root or a layer. A container supplies an entry point and must include a Runtime API client. The AWS OS-only AL2023 image includes the local Runtime Interface Emulator (RIE). ZIPs need a compatible executable and all its dependencies. Images package the userspace as well. This project ships an image. [Custom runtimes](https://docs.aws.amazon.com/lambda/latest/dg/runtimes-custom.html) · [Container requirements](https://docs.aws.amazon.com/lambda/latest/dg/images-create.html)

A warm environment loops over invocations. GET next can block while the environment is frozen. Read the request ID, absolute deadline in Unix milliseconds, invoked ARN and trace header afresh each time. Propagate the trace to _X_AMZN_TRACE_ID. POST a single response or invocation error. Initialization errors have a separate endpoint. RIE exercises the interface locally, with production IAM, orchestration and freeze/thaw outside its scope. [Runtime API](https://docs.aws.amazon.com/lambda/latest/dg/runtimes-api.html) · [RIE](https://github.com/aws/aws-lambda-runtime-interface-emulator)

## Lean

Lake compiles an executable target through generated C and a native linker. A library target exposes importable modules. The selected stable release has derived FromJson/ToJson, IO.getEnv, catchable IO errors, temporary files and a subprocess API with argv and stdin. Its Std.Http entry point documents an HTTP/1.1 server and sans-I/O protocol components. Building a client from these would add protocol work. Use a small POSIX binding for updating the current process trace environment. [Lake](https://lean-lang.org/doc/reference/latest/Build-Tools-and-Distribution/Lake/) · [Pinned Lean source](https://github.com/leanprover/lean4/tree/v4.31.0/src) · [Std.Http](https://github.com/leanprover/lean4/blob/v4.31.0/src/Std/Http.lean)

macOS executables cannot be deployed to Linux. Build and check shared library resolution in the target AL2023 image. AArch64 would require its own toolchain, Lambda image architecture and validation. It was untested at the time of this note; see the [ARM64 measurements](https://github.com/mashharuki/lean-lambda-runtime/blob/main/docs/investigations/2026-12-arm64.md). [Lean releases](https://github.com/leanprover/lean4/releases/tag/v4.31.0)

## Prior art

The Rust runtime separates the protocol client from typed handlers and reports handler failures through the API. Go exposes lambda.Start and packages the compiled entry point as bootstrap. Haskell hal uses typed handlers and documents building for Lambda with Docker. The OCaml runtime also packages native handlers and draws on the Rust design. These projects informed the single-call entry point and separation of transport. [Rust](https://github.com/aws/aws-lambda-rust-runtime) · [Go](https://github.com/aws/aws-lambda-go) · [Haskell](https://github.com/Nike-Inc/hal) · [OCaml](https://github.com/anmonteiro/aws-lambda-ocaml-runtime)

A web search for “Lean4 AWS Lambda custom runtime” did not identify a general-purpose Lean runtime. Coverage of private projects, other names and unindexed repositories is unknown. Production AWS behavior and ARM compatibility require separate verification.

## Dependency and license review

Lean and Lake use Apache-2.0 and distribute notices for bundled components. curl uses the curl license. The AWS base supplies its own OS packages and RIE (Apache-2.0). The CDK lockfile records Apache-2.0 for CDK, constructs and TypeScript and MIT for the Node type packages. Bundled libraries carry additional notices in their distributions. Check those notices again when preparing redistribution. [Lean licenses](https://github.com/leanprover/lean4/blob/v4.31.0/LICENSES) · [curl license](https://curl.se/docs/copyright.html) · [AWS CDK license](https://github.com/aws/aws-cdk/blob/main/LICENSE)

## Related project (note added 2026-12-26)

[paulbutcher/lean-aws-lambda](https://github.com/paulbutcher/lean-aws-lambda) is a Lean runtime for Lambda. Its README describes two packages: a JSON runtime for any trigger, and an adapter from API Gateway payload format 2.0 to `Std.Http`, with a 6 MB response limit and no response streaming. Only its README was read; its code was not evaluated. It supersedes the earlier statement that the search found no general-purpose Lean runtime.
