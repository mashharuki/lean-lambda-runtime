---
slug: /
title: Lean Lambda Runtime
description: Run typed Lean 4 applications on AWS Lambda custom runtimes.
---

import Link from '@docusaurus/Link';

# Bringing Formal Verification to Serverless Computing

Run typed Lean 4 applications on AWS Lambda with a small custom runtime. Keep application logic, JSON types, and formal proofs in one Lean project.

:::info Prototype
The runtime has been tested locally with the AWS Lambda Runtime Interface Emulator, and an earlier build of the Hello World sample has run on AWS Lambda (x86_64, 1024 MiB). The API may change.
:::

<div className="hero-actions">
  <Link className="button button--primary button--lg" to="/docs/cdk-quickstart">Deploy with CDK</Link>
  <Link className="button button--secondary button--lg" to="/docs/architecture">Explore the architecture</Link>
  <Link className="button button--secondary button--lg" href="https://github.com/mashharuki/lean-lambda-runtime">View on GitHub</Link>
</div>

## A typed Lambda handler

```lean
import AwsLambda

open Lean AwsLambda

structure Request where
  name : String
  deriving FromJson

structure Response where
  message : String
  deriving ToJson

def handler (req : Request) : IO Response :=
  pure { message := s!"Hello, {req.name}!" }

def main : IO Unit := Lambda.run handler
```

## Quick start

Install Lean 4.37.1 with elan, Docker, curl, Python 3, and GNU Make. From the repository root:

```sh
make test
make rie
```

`make test` builds the sample, checks the Lean proofs, and runs a mock Runtime API integration test. `make rie` builds the Amazon Linux 2023 x86_64 image (ARM64 with `ARCH=arm64`) and exercises repeated invocations in the local emulator.

To send a sample request interactively, run `make run`, then from another terminal run:

```sh
make invoke
```

## How it works

```mermaid
flowchart LR
  API[AWS Lambda Runtime API] <-->|HTTP| Http[Lean HTTP client]
  Http <--> Loop[Lean invocation loop]
  Loop -->|typed event and context| Handler[Lean handler]
  Handler -->|JSON response or error| Loop
```

## Formal verification

Kernel-checked theorems cover the code that handles each invocation: a usable request ID gets exactly one POST attempt, a failed POST is not retried, and rejected events never reach the handler. Two further properties describe a pure lifecycle model. The proofs do not prove the network, operating system, compiler, handler, or AWS service correct. See the [specification](specification.md) for the exact statements.

## Current scope

- Lean 4.37.1
- Linux x86_64 (default) or ARM64
- Amazon Linux 2023 Lambda container image
- One JSON event and response per invocation
- 6 MiB event body limit
- No response streaming, Lambda Extensions, or AWS deployment automation

The example CDK stack can be built and synthesized locally. Review the template before deploying to an AWS account.
