# Lean Lambda Hello World

A starting point for a Lean 4 function on AWS Lambda, using [lean-lambda-runtime](https://github.com/mashharuki/lean-lambda-runtime) v0.2.0. Copy this directory into your own repository.

You need Docker (Linux x86_64 or ARM64 builds) and, to deploy, Node.js 24 and an AWS profile. The Docker build installs Lean; its version in `lean-toolchain` must match the runtime release.

## Run locally

```sh
docker build --platform linux/amd64 --provenance=false -t lean-lambda-hello .
docker run --rm --platform linux/amd64 -p 127.0.0.1:9000:8080 lean-lambda-hello
```

For ARM64, use `--platform linux/arm64` in both commands.

In a second terminal:

```sh
curl -fsS -d '{"name":"Lean"}' http://127.0.0.1:9000/2015-03-31/functions/function/invocations
```

Expect `{"message":"Hello, Lean!"}`. Stop the emulator with Ctrl-C.

The handler is in `Main.lean`. The first build writes no `lake-manifest.json` to your directory because it runs inside Docker. To pin the dependency revision, install Lean with elan, run `lake update` here and commit the manifest.

## Deploy

These commands create AWS resources. Bootstrap CDK once per account and region.

```sh
cd infra
npm ci
npm run build
npx cdk bootstrap
BUILDX_NO_DEFAULT_ATTESTATIONS=1 npm run deploy
```

The function uses x86_64 by default. For ARM64, deploy with `npm run deploy -- -c arch=arm64`, and pass the same option on every later deployment.

Invoke the function using the `FunctionName` output:

```sh
aws lambda invoke --function-name FUNCTION_NAME --cli-binary-format raw-in-base64-out \
  --payload '{"name":"Lean"}' response.json && cat response.json
```

## Remove

```sh
npm run destroy
```

The log group is retained. Delete it separately if you no longer need it.

The image sets `LEAN_STACK_SIZE_KB=8192`, and the function uses 1024 MiB of memory. The setting also bounds the handler's own recursion: deep recursion that fits in Lean's 1 GiB default aborts the process with a stack overflow, which the runtime cannot report as `HandlerError`. Raise the value for such handlers.
