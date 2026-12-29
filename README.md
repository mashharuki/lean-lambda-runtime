![](./website/static/img/lean-lambda-banner-16x9.png)

# lean-lambda-runtime

[![CI](https://github.com/mashharuki/lean-lambda-runtime/actions/workflows/ci.yml/badge.svg)](https://github.com/mashharuki/lean-lambda-runtime/actions/workflows/ci.yml)

Bringing Formal Verification to Serverless Computing.

**Project status: early release (0.3.0).** The code is tested locally with the Lambda Runtime Interface Emulator and has been measured on AWS Lambda (x86_64 and ARM64, 128 to 1024 MiB, ap-northeast-1). The handler API may change. [Changelog](CHANGELOG.md)

This is an unofficial community project. It is not affiliated with AWS or the Lean FRO.

Run a typed Lean 4 handler on AWS Lambda. This library handles the Runtime API protocol, so an application can keep its business logic and proofs in the same Lean project. The MVP targets **Lean 4.37.1**, **Linux x86_64 or ARM64** and the **Amazon Linux 2023 OS-only Lambda image**.

```mermaid
flowchart LR
  API[AWS Lambda Runtime API] <-->|HTTP| Http[Lean HTTP client]
  Http <--> Loop[Lean invocation loop]
  Loop -->|context and decoded event| Handler[Typed Lean handler]
  Handler -->|result or IO error| Loop
```

## Quick start

Copy [`examples/template/`](examples/template/) into your project and, with Docker running:

```sh
docker build --platform linux/amd64 --provenance=false -t lean-lambda-hello .
docker run --rm --platform linux/amd64 -p 127.0.0.1:9000:8080 lean-lambda-hello
```

Then, from another terminal:

```sh
curl -fsS -d '{"name":"Lean"}' http://127.0.0.1:9000/2015-03-31/functions/function/invocations
# {"message":"Hello, Lean!"}
```

For ARM64, use `--platform linux/arm64` in both commands. The [template README](examples/template/README.md) covers deployment.

## Add to an existing Lake project

Use Lean 4.37.1 and add to `lakefile.lean`:

```lean
require «lean-lambda-runtime» from git
  "https://github.com/mashharuki/lean-lambda-runtime.git" @ "v0.3.0"
```

Then `import AwsLambda`. The image that runs the executable should set `LEAN_STACK_SIZE_KB=8192` (see the template Dockerfile). The setting also bounds the handler's own recursion: deep recursion that fits in Lean's 1 GiB default aborts the process with a stack overflow, which the runtime cannot report as `HandlerError`. Raise the value for such handlers.

## Work on this repository

From the repository root, use GNU Make, elan (Lean toolchain manager), curl and Python 3:

```sh
make test
```

This builds Hello World, checks the Lean proofs and runs the executable against a mock Lambda Runtime API. Use `make build` for a build alone or `make help` to list all commands.

The Lake project is at the repository root, with the runtime sources in `lean/`, sample handlers in `examples/`, and tests and proof checks in `tests/`. Run Lake and Make commands from the root.

## Formatting and linting

With Node.js 24 and npm installed, run `make format` to format CDK TypeScript and JSON. Run `make lint` to check CDK formatting, imports and lint rules, and run Lean's built-in linters. Make and CI build with `--wfail`, which treats Lean warnings as errors. Lean editor whitespace settings live in `.editorconfig`.

## Hello World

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

The native executable expects AWS_LAMBDA_RUNTIME_API from Lambda or a mock. For one-time initialization and access to the request ID, absolute deadline, invoked ARN and trace ID, use Lambda.runWithInit.

## Run locally with RIE

```sh
make rie
```

With Docker running, this builds the x86_64 image (or ARM64 with `make rie ARCH=arm64`) and checks warm requests and a 6 MiB event in one emulator with a 256 MiB memory limit. This is a local check: it does not reproduce the Lambda sandbox, and an earlier build aborted on Lambda at 512 MiB or less (see [Verification and known limitations](#verification-and-known-limitations)). To try the sample interactively, start it with `make run`, then invoke it from a second terminal:

```sh
make invoke
# {"message":"Hello, Lean!"}
```

Stop the foreground emulator with Ctrl-C. To run the full local CI suite, including CDK synthesis, install Node.js 24 with npm and run `make check`.

## API Gateway example

The API Gateway sample connects `GET /hello` on an HTTP API to a [Lean handler](examples/apigateway-lambda/ApiGateway.lean) using a payload 2.0 proxy integration. See the [local checks and AWS smoke test](website/docs/cdk-quickstart.md#api-gateway-and-lean-lambda).

The [DynamoDB sample](website/docs/cdk-quickstart.md#read-and-write-items-in-dynamodb) exposes public `PUT /items/{id}` and `GET /items/{id}` routes. Its Lean handler calls DynamoDB using HTTPS and curl's AWS Signature Version 4 support.

## Deploy the sample

See the [CDK quickstart](website/docs/cdk-quickstart.md) for AWS setup, invocation, and cleanup.

The three CDK projects share one npm lockfile in `examples/`. From the repository root, run `make synth` to build and synthesize all three projects. Each writes its template to its own `cdk.out/` directory.

| CDK project | Stack |
| --- | --- |
| [Hello World](examples/hello-world/infra/) | `LeanLambda` |
| [API Gateway and Lean Lambda](examples/apigateway-lambda/infra/) | `LeanApiGateway` |
| [API Gateway, Lean Lambda and DynamoDB](examples/apigateway-lambda-dynamodb/infra/) | `LeanApiGatewayDynamoDb` |

Set `CDK_PROJECT` to a directory name to build, synthesize, or deploy one project. For example, run `make synth CDK_PROJECT=apigateway-lambda`. Deployment defaults to Hello World.

The image and function use x86_64 by default. Add `ARCH=arm64` to `make synth` or `make deploy` to use ARM64.

After deployment has been approved, select the AWS profile and region for the target account and start Docker. Bootstrap the environment once if required, then deploy. These targets create AWS resources:

```sh
make bootstrap CDK_ENV=aws://ACCOUNT_ID/REGION
make deploy
```

After deployment, run `make invoke-aws` to call the function with the sample event and print the response.

The stack outputs the function and log group names. It provisions a 1024 MiB function (an earlier build aborted with `failed to create thread` on Lambda at 512 MiB or less) with a 15-second timeout and one week of log retention. The bootstrap environment holds the Docker image asset. CI builds and synthesizes locally.

## Verification and known limitations

Kernel-checked theorems cover `stepWith`, the code that handles each invocation: a usable request ID gets exactly one POST attempt, a failed POST is not retried, and rejected events never reach the handler. They depend only on Lean's standard axioms. Two earlier theorems about a pure lifecycle model have no axiom dependencies. The `serve` loop as a whole, the C binding, compiler, HTTP client, network and AWS environment are outside these proofs. [Specification](website/docs/specification.md)

The MVP processes one complete UTF-8 JSON event at a time. The HTTP client reads each body in memory over one TCP connection per invocation and enforces a 6 MiB limit on events. A larger event with a valid request ID receives an EventTooLarge error. A response over 6 MiB is reported as ResponseTooLarge. Accepted events are decoded in memory. JSON structure and handler allocations also affect peak memory. Fatal process errors and Lambda timeouts can interrupt a handler. A lost POST acknowledgement ends the worker. Delivery and application side effects require application-level idempotency. The MVP supports a host:port Runtime API authority and a single compiled handler per image. The Hello World image ran successfully on Lambda at 768 MiB and above and aborted with `failed to create thread` at 512 MiB and below. The likely cause is the 1 GiB stack that Lean reserves per thread. The image now sets `LEAN_STACK_SIZE_KB=8192`, with which it runs at 128 MiB (verified on Lambda, x86_64 and ARM64, ap-northeast-1). `make rie` runs under a 256 MiB container limit, which does not reproduce the abort, but it checks that the large stacks are gone. On ARM64 only the Hello World sample was run on Lambda. Streaming and production performance remain unverified. [Measurements](docs/investigations)

## Project guide

[Research](website/docs/research.md) · [Architecture](website/docs/architecture.md) · [HTTP decision](website/docs/adr/0001-http.md) · [Roadmap](website/docs/roadmap.md) · [Contributing](.github/CONTRIBUTING.md) · [Security](.github/SECURITY.md)

Licensed under [Apache-2.0](LICENSE).


## Project website

The Docusaurus site uses the README for its introduction and examples, and publishes the design documents from `website/docs/`. Install Node.js 24 and run the development server from the repository root:

```sh
make site-dev
```

Build the static site with `make site-build`. GitHub Actions publishes it when changes reach `main`. In the repository settings, enable **Pages** with **GitHub Actions** as the build and deployment source. The site URL is `https://mashharuki.github.io/lean-lambda-runtime/`.
