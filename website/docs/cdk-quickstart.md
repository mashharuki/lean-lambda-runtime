---
title: Deploy your first Lambda with CDK
sidebar_label: CDK quickstart
description: Deploy, invoke, and remove the Lean Lambda Runtime Hello World sample on AWS.
---

Deploy the repository's Hello World handler as a Lambda container image, on x86_64 by default or on ARM64. The `LeanLambda` CDK stack creates the function, its execution role, and a CloudWatch log group with one week of log retention.

:::info Prototype
The sample has been tested with the local Lambda Runtime Interface Emulator and an earlier build was deployed to AWS Lambda (x86_64, 1024 MiB, ap-northeast-1), where the invocation below returned the expected response. That build aborted with `failed to create thread` at 512 MiB or less, which the emulator does not reproduce. The current build uses smaller thread stacks and runs on Lambda from 128 MiB.
:::

## Before you begin

- Clone this repository and run the commands from its root in a Bash or Zsh shell.
- Install GNU Make, Node.js 24 with npm, AWS CLI v2, and Docker with support for building Linux images for the architecture you deploy (x86_64 by default). Start Docker before deploying. The Docker build installs the pinned Lean toolchain.
- Use an AWS profile authorized to deploy the stack, publish its image, read its CloudFormation outputs, and invoke the function. If the environment needs bootstrapping, use an identity authorized to create the CDK bootstrap resources.

## 1. Select and prepare the AWS environment

Replace the profile and region with your deployment target. Confirm the account and role printed by STS before creating resources.

```sh
export AWS_PROFILE=my-sandbox
export AWS_REGION=us-west-2
export AWS_DEFAULT_REGION="$AWS_REGION"

aws sts get-caller-identity
```

Install the locked dependencies, build the Hello World CDK app, and synthesize its CloudFormation template locally.

```sh
make synth CDK_PROJECT=hello-world
```

Review `examples/hello-world/infra/cdk.out/LeanLambda.template.json`, including the Lambda execution role and its CloudWatch Logs permissions.

If CDK has yet to bootstrap this account and region, run the following. Bootstrapping creates the shared `CDKToolkit` stack, including the Amazon ECR repository used to publish the image. [AWS CDK bootstrapping guide](https://docs.aws.amazon.com/cdk/v2/guide/bootstrapping-env.html)

```sh
if account_id="$(aws sts get-caller-identity --query Account --output text)"; then
  make bootstrap CDK_ENV="aws://$account_id/$AWS_REGION"
fi
```

## 2. Deploy the sample

This command builds the image locally, publishes it to the bootstrap ECR repository, and deploys the `LeanLambda` stack. Review any IAM changes shown by CDK before confirming. [AWS CDK deploy reference](https://docs.aws.amazon.com/cdk/v2/guide/ref-cli-cmd-deploy.html)

```sh
make deploy
```

For ARM64, run `make deploy ARCH=arm64`, and pass the same option on every later deployment and to `make synth`.

When the stack is ready, CDK prints the function and log group names under `Outputs`.

![Terminal output of cdk deploy showing LeanLambda deployed and its FunctionName and LogGroupName outputs](../static/img/0.jpg)

The deployed function also appears in the Lambda console as a container image function on x86_64. The AWS account ID is masked in this screenshot.

![Lambda console page of the deployed function showing the container image and x86_64 architecture, with the account ID masked](../static/img/1.jpg)

## 3. Invoke the function

Use the same profile and region. Read the generated function name from the stack output and invoke it synchronously with a JSON event. [AWS CLI invoke reference](https://docs.aws.amazon.com/cli/latest/reference/lambda/invoke.html)

```sh
if function_name="$(aws cloudformation describe-stacks \
  --stack-name LeanLambda \
  --query "Stacks[0].Outputs[?OutputKey=='FunctionName'].OutputValue | [0]" \
  --output text)"; then
  aws lambda invoke \
    --function-name "$function_name" \
    --cli-binary-format raw-in-base64-out \
    --payload '{"name":"Lean"}' \
    examples/hello-world/infra/cdk.out/hello-response.json &&
  cat examples/hello-world/infra/cdk.out/hello-response.json
fi
```

On success, the CLI metadata shows `"StatusCode": 200` without a `FunctionError` field. The response file contains this JSON.

```json
{"message":"Hello, Lean!"}
```

![Terminal output of aws lambda invoke showing StatusCode 200 and the response message Hello, Lean!](../static/img/2.jpg)

`make invoke-aws` runs the same call.

## 4. Clean up

Confirm deletion of the sample stack when CDK prompts. CloudFormation removes the function and its role. The stack retains its CloudWatch log group, and the shared `CDKToolkit` stack and its ECR image remain. If you no longer need the retained logs, delete the group listed in the `LogGroupName` stack output after destroying the sample.

```sh
(cd examples/hello-world/infra && npx --no-install cdk destroy LeanLambda)
```

## API Gateway and Lean Lambda

The `LeanApiGateway` stack exposes `GET /hello` through an HTTP API. API Gateway sends the request to the [Lean handler](../../examples/apigateway-lambda/ApiGateway.lean) using a Lambda proxy integration with payload format 2.0. The handler uses `Lean` when the `name` query parameter is omitted and returns HTTP 400 when the name is blank. [AWS payload format documentation](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-lambda.html)

### Local verification

```sh
make integration
make synth CDK_PROJECT=apigateway-lambda
```

The integration test runs the Lean executable against a mock Lambda Runtime API and checks the proxy response. Synthesis writes the gateway configuration and permissions to `examples/apigateway-lambda/infra/cdk.out/LeanApiGateway.template.json`.

Build the image and start the Lambda Runtime Interface Emulator in one terminal, from the repository root. For ARM64, use `--platform linux/arm64` in both commands.

```sh
docker build --platform linux/amd64 --provenance=false -f docker/Dockerfile \
  --build-arg LEAN_EXECUTABLE=apigateway -t lean-lambda:apigateway .
docker run --rm --platform linux/amd64 -p 127.0.0.1:9001:8080 lean-lambda:apigateway
```

From a second terminal, send the sample HTTP API event. Expect a proxy response with status code 200 and the string body `{"message":"Hello, Lambda!"}`. Stop the emulator with Ctrl-C after the check.

```sh
curl -fsS --json @tests/apigateway-event.json \
  http://127.0.0.1:9001/2015-03-31/functions/function/invocations
```

### AWS smoke test

Use the AWS environment selected above. After approval to deploy, create the sample stack. This creates a public, unauthenticated endpoint.

```sh
make deploy CDK_PROJECT=apigateway-lambda
```

The first two requests should return HTTP 200 with `{"message":"Hello, Lean!"}` and `{"message":"Hello, Lambda!"}`, respectively. The third should return HTTP 400.

```sh
if hello_url="$(aws cloudformation describe-stacks --stack-name LeanApiGateway \
  --query "Stacks[0].Outputs[?OutputKey=='HelloUrl'].OutputValue | [0]" --output text)"; then
  curl -i "$hello_url"
  curl -i --get --data-urlencode 'name=Lambda' "$hello_url"
  curl -i --get --data-urlencode 'name= ' "$hello_url"
fi
```

Remove the stack when finished. The stack retains the CloudWatch log group listed in the `LogGroupName` output.

```sh
(cd examples/apigateway-lambda/infra && npx --no-install cdk destroy LeanApiGateway)
```

## Read and write items in DynamoDB

The `LeanApiGatewayDynamoDb` stack connects two public HTTP API routes to the [Lean item handler](../../examples/apigateway-lambda-dynamodb/ItemApi.lean). Anyone with the endpoint URL can read or overwrite demo items.

| Route | Result |
| --- | --- |
| `PUT /items/{id}` with `{"value":"Hello from Lean"}` | Stores or replaces the item and responds with HTTP 200. |
| `GET /items/{id}` | Returns the stored item with HTTP 200, or HTTP 404 if it does not exist. |

The ID is the table's string partition key. The handler accepts JSON text with a string value of up to 16 KiB. It uses a strongly consistent read so a GET can immediately follow a successful PUT. The Lambda execution role permits only `GetItem` and `PutItem` on the sample table. The Lean client uses curl to sign its HTTPS requests with the execution role's temporary credentials. [DynamoDB API and request signing](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Programming.LowLevelAPI.html)

### Run the local checks

```sh
make integration
make synth CDK_PROJECT=apigateway-lambda-dynamodb
```

The integration test runs the Lean executable against a mock Lambda Runtime API and a DynamoDB test double. It checks the item round trip, request format, validation and error responses. Review the synthesized IAM policies and routes in `examples/apigateway-lambda-dynamodb/infra/cdk.out/LeanApiGatewayDynamoDb.template.json`.

### Verify on AWS

Use the AWS profile and region selected above. After approval to deploy, create or update the sample stack.

```sh
make deploy CDK_PROJECT=apigateway-lambda-dynamodb
```

Run the smoke test in Bash or Zsh. Both calls should return `{"id":"demo","value":"Hello from Lean"}`.

```sh
(
  set -e
  items_url="$(aws cloudformation describe-stacks --stack-name LeanApiGatewayDynamoDb \
    --query "Stacks[0].Outputs[?OutputKey=='ItemsUrl'].OutputValue | [0]" --output text)"
  curl -fsS --request PUT --json '{"value":"Hello from Lean"}' "$items_url/demo"
  printf '\n'
  curl -fsS "$items_url/demo"
  printf '\n'
)
```

Destroy the stack when finished. The stack retains the table and CloudWatch log group listed in the `TableName` and `LogGroupName` outputs.

```sh
(cd examples/apigateway-lambda-dynamodb/infra && npx --no-install cdk destroy LeanApiGatewayDynamoDb)
```
