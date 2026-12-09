# Changelog

## Unreleased

This is the initial prototype. The public API and packaging may change before the first release.

### Added

- Typed Lean handlers with JSON decoding and encoding, per-invocation metadata, and one-time initialization.
- A sequential Runtime API loop with separate initialization and invocation error reporting. A failed terminal POST ends the worker.
- Two kernel-checked properties of the lifecycle model covering request ID preservation and the initial state transition.
- A Hello World sample, an x86_64 Amazon Linux 2023 container image and a CDK stack for manual deployment.
- A CDK quickstart for deploying, invoking and removing the Hello World stack, plus a new documentation logo and favicon.
- Make targets for local development and CI, including mock HTTP tests, emulator invocations and CDK synthesis.
- GitHub issue forms for bug reports and feature requests, and a pull request template for changes and verification results.
- `make invoke-aws` to invoke the deployed sample function and print its response.

### Changed

- Limit buffered invocation events to 6 MiB and report EventTooLarge for oversized events. The curl transport requires curl 8.4 or newer for unknown-length transfers.
- Confirm that the Hello World sample runs on AWS Lambda, and add the deploy and invoke results to the CDK quickstart.
- Raise the sample function to 1024 MiB. At 512 MiB or less the Lean runtime aborts on Lambda with `failed to create thread`, which the 256 MiB local emulator check does not reproduce.
- Update the CDK library to 2.278.0 and the CLI to 2.1149.0.

- Enable Lean lint checks during builds and add Biome formatting and lint checks for CDK.

- Add a Docusaurus project website with documentation pages and a GitHub Pages deployment workflow.
