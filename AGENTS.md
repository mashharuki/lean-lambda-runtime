# Working on lean-lambda-runtime

Bring formally verified Lean applications to Lambda. Keep the handler, Runtime API client, loop and model in Lean. Keep HTTP behind Transport and limit native code to the POSIX trace binding. Keep each CDK project under examples/<name>/infra/.

Use typed data at boundaries, explicit errors, English source and documentation, and small modules. Preserve the documented handler API. Never include secrets, event payloads or raw handler exceptions in diagnostics. Pass external command arguments separately. Keep the target authority and request ID validation ahead of URL construction. Never retry a failed terminal POST.

Run `make check` from the repository root before completing a change. Use `make help` for individual checks. Record user-visible changes in the Unreleased section of CHANGELOG.md.

Maintain the specification alongside each proof. Do not use sorry, admit or unproved custom axioms. Include a kernel axiom check for new guarantees. Record whether a property covers the pure model, IO behavior under tests or actual AWS execution. Review the synthesized IAM policy, dependency and license changes, README examples and test results. Report unverified items. Obtain explicit authorization before AWS deployment, external publication or a push.
