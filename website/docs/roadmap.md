# Roadmap

Version 0.1.0 focuses on installation: a root Lake package, a consumer template and protocol fixes.

1. Verification: one POST attempt per invocation and properties of the input boundaries are proved about `stepWith`. Open: the unbounded `serve` loop and the Runtime API authority parser.
2. Performance: cold starts and memory are measured and the runtime now has its own HTTP client; it is measured on Lambda (x86_64); next, evaluate ARM64.
3. Consider response streaming, SnapStart, Managed Instances concurrency, Lambda Extensions, ZIP packaging and event types separately.

Possible downstream applications include x402 payments and a Japanese acrostic (あいうえお作文) verification API. These are outside the runtime MVP.
