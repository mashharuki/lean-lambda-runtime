import {
  App,
  aws_ecr_assets as assets,
  CfnOutput,
  Duration,
  aws_iam as iam,
  aws_lambda as lambda,
  aws_logs as logs,
  Stack,
} from "aws-cdk-lib";
import * as path from "node:path";

const app = new App();
// The stack is created in the default account and region of the CLI.
const stack = new Stack(app, "LeanLambda");

// log group and role 
const group = new logs.LogGroup(stack, "Logs", {
  retention: logs.RetentionDays.ONE_WEEK,
});

const role = new iam.Role(stack, "ExecutionRole", {
  assumedBy: new iam.ServicePrincipal("lambda.amazonaws.com"),
});

// CloudFormation creates the group. The worker only needs to create streams and append records.
role.addToPolicy(
  new iam.PolicyStatement({
    actions: ["logs:CreateLogStream", "logs:PutLogEvents"],
    resources: [group.logGroupArn],
  }),
);

// Lambda function
const fn = new lambda.DockerImageFunction(stack, "Hello", {
  code: lambda.DockerImageCode.fromImageAsset(
    path.resolve(__dirname, "../../.."),
    {
      platform: assets.Platform.LINUX_AMD64,
      // Stage only build inputs from the repository root, keeping local files out of the asset.
      exclude: [
        "**",
        "!Dockerfile",
        "!.dockerignore",
        "!lean-toolchain",
        "!lakefile.lean",
        "!lake-manifest.json",
        "!AwsLambda.lean",
        "!AwsLambda",
        "!AwsLambda/**",
        "!examples",
        "!examples/**",
        "!LICENSE",
      ],
    },
  ),
  architecture: lambda.Architecture.X86_64,
  timeout: Duration.seconds(15),
  // The Lean runtime fails to create threads on Lambda at 256-512 MiB (verified working from 768 MiB).
  memorySize: 1024,
  role,
  logGroup: group,
});

// ================================================================
// Outputs
// ================================================================
new CfnOutput(stack, "FunctionName", { value: fn.functionName });
new CfnOutput(stack, "LogGroupName", { value: group.logGroupName });
