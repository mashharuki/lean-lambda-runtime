# Roadmap

1. Validate a manually approved deployment, measure cold starts and curl process cost, and record memory use.
2. Extend the lifecycle model to execution histories and prove terminal-outcome uniqueness. Relate the IO loop to the model and document remaining assumptions.
3. Evaluate ARM64 packaging and a Lean HTTP client. Consider response streaming, Lambda Extensions, ZIP packaging and API Gateway adapters separately.
4. Design release artifacts, supply-chain checks and opt-in deployment automation before a formal package release.

Possible downstream applications include x402 payments and a Japanese acrostic (あいうえお作文) verification API. These are outside the runtime MVP.
