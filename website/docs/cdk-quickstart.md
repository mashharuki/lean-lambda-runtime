---
title: Deploy your first Lambda with CDK
sidebar_label: CDK quickstart
description: Deploy, invoke, and remove the Lean Lambda Runtime Hello World sample on AWS.
---

Deploy the repository's Hello World handler as an x86_64 Lambda container image. The `LeanLambda` CDK stack creates the function, its execution role, and a CloudWatch log group with one week of log retention.

:::info Prototype
The sample has been tested with the local Lambda Runtime Interface Emulator and deployed to AWS Lambda (x86_64, 1024 MiB, ap-northeast-1), where the invocation below returned the expected response. The function needs more than 512 MiB: the sample aborts with `failed to create thread` at 512 MiB or less, which the emulator does not reproduce.
:::

## Before you begin

- Clone this repository and run the commands from its root in a Bash or Zsh shell.
- Install GNU Make, Node.js 24 with npm, AWS CLI v2, and Docker with support for building Linux x86_64 images. Start Docker before deploying. The Docker build installs the pinned Lean toolchain.
- Use an AWS profile authorized to deploy the stack, publish its image, read its CloudFormation outputs, and invoke the function. If the environment needs bootstrapping, use an identity authorized to create the CDK bootstrap resources.

## 1. Select and prepare the AWS environment

Replace the profile and region with your deployment target. Confirm the account and role printed by STS before creating resources.

```sh
export AWS_PROFILE=my-sandbox
export AWS_REGION=us-west-2
export AWS_DEFAULT_REGION="$AWS_REGION"

aws sts get-caller-identity
```

Install the locked dependencies, build the CDK app, and synthesize the CloudFormation template locally.

```sh
make synth
```

Review `infra/cdk/cdk.out/LeanLambda.template.json`, including the Lambda execution role and its CloudWatch Logs permissions.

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
    infra/cdk/cdk.out/hello-response.json &&
  cat infra/cdk/cdk.out/hello-response.json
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
(cd infra/cdk && npx --no-install cdk destroy LeanLambda)
```
