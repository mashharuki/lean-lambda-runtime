# Changelog

## Unreleased

## 0.3.0

The samples and the template can now target ARM64 as well as x86_64. The runtime library is unchanged from 0.2.0.

- Support ARM64. x86_64 stays the default. Use `docker build --platform linux/arm64`, `ARCH=arm64` with the Make targets, or `-c arch=arm64` with CDK. The runtime code is unchanged. Measurements are in `docs/investigations/2026-12-arm64.md`.
- `scripts/aws-bench.py` creates its Python baseline with the architecture of the measured function.
- The Dockerfiles select the architecture with `TARGETARCH`, so they need BuildKit (the default builder in current Docker versions).
- Fix the API Gateway image build command in the CDK quickstart, which did not name the Dockerfile.

## 0.2.0

The runtime now talks to the Runtime API with its own HTTP client, which makes warm invocations much faster.

### Breaking changes

- `curlTransport` is replaced by `socketTransport : IO Transport`. Code that only calls `Lambda.run` needs no change.

### Changes

- Reorganize the repository: each sample keeps its CDK project in `examples/<name>/infra/`, the consumer template moves to `examples/template/`, the image definition to `docker/Dockerfile`, the contributing and security guides to `.github/`, and the library sources to `lean/`. Module names and the `require` line are unchanged. The `v0.1.0` tag keeps the old paths.
- Move the handling of one invocation into `stepWith`, written against abstract effects. `Lambda.step` behaves as before.
- Prove properties of that code: one POST attempt per usable request ID with no retry, no handler call for rejected events, and safe characters in accepted identifiers.
- Add `scripts/aws-bench.py`, which measures cold starts, warm duration and memory of a deployed function.
- Replace the curl transport with an HTTP client written in Lean, to avoid starting two processes per invocation. `curlTransport` is replaced by `socketTransport : IO Transport`. The runtime no longer needs curl in the image.
- Read the Runtime API response in units of up to 1 MiB, which keeps large events fast on low-memory functions.
- Verify on AWS (x86_64, ap-northeast-1) that the image runs from 128 MiB with `LEAN_STACK_SIZE_KB=8192`. Measurements are in `docs/investigations/`.

## 0.1.0

The first release. The public API and packaging may still change.

### Added

- Add a consumer template in `templates/hello-world/` with `make template-test` as its acceptance check.
- Report a response over 6 MiB as `ResponseTooLarge` and keep the worker running.
- Read `Lambda-Runtime-Invocation-Id`, expose it as `Context.invocationId` and return it with the result. `Transport` now takes request headers.
- Typed Lean handlers with JSON decoding and encoding, per-invocation metadata, and one-time initialization.
- A sequential Runtime API loop with separate initialization and invocation error reporting. A failed terminal POST ends the worker.
- Two kernel-checked properties of the lifecycle model covering request ID preservation and the initial state transition.
- A Hello World sample, an x86_64 Amazon Linux 2023 container image and a CDK stack for manual deployment.
- A CDK quickstart for deploying, invoking and removing the Hello World stack, plus a new documentation logo and favicon.
- Make targets for local development and CI, including mock HTTP tests, emulator invocations and CDK synthesis.
- GitHub issue forms for bug reports and feature requests, and a pull request template for changes and verification results.
- `make invoke-aws` to invoke the deployed sample function and print its response.
- An API Gateway HTTP API example with a typed Lean handler for `GET /hello`, a CDK stack, and local checks for payload format 2.0.
- A public item API backed by DynamoDB, with a Lean client for `GetItem` and `PutItem` and a separate CDK stack.

### Changed

- Place the Lake project at the repository root so other projects can add the library with `require`.
- Split the CDK stacks into three projects under `infra/`. Select a project with `CDK_PROJECT` or run `make synth` to synthesize all three.

- Limit buffered invocation events to 6 MiB and report EventTooLarge for oversized events. The curl transport requires curl 8.4 or newer for unknown-length transfers.
- Confirm that the Hello World sample runs on AWS Lambda, and add the deploy and invoke results to the CDK quickstart.
- Set `LEAN_STACK_SIZE_KB=8192` in the image, replacing Lean's 1 GiB thread stacks. This is expected to fix the low-memory abort and is not yet verified on AWS.
- Raise the sample function to 1024 MiB. At 512 MiB or less the Lean runtime aborts on Lambda with `failed to create thread`, which the 256 MiB local emulator check does not reproduce.
- Update Lean from 4.31.0 to 4.37.1.
- Update the CDK library to 2.278.0 and the CLI to 2.1149.0.

- Treat warnings as errors in Make and CI (`--wfail`) instead of the package options, so dependents are not affected.
- Enable Lean lint checks during builds and add Biome formatting and lint checks for CDK.

- Add a Docusaurus project website with documentation pages and a GitHub Pages deployment workflow.
- Add dependency scanning with Trivy (SCA) and static analysis with Semgrep (SAST) to CI. Both report to the Security tab and fail on findings. Findings in the documentation site's dependencies are reported without failing CI.
- Lock GitHub Actions to commits in `.github/workflows/actions.lock`.
