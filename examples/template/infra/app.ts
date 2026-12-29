import * as path from "node:path";
import {
  App,
  CfnOutput,
  Duration,
  IgnoreMode,
  aws_ecr_assets as assets,
  aws_iam as iam,
  aws_lambda as lambda,
  aws_logs as logs,
  Stack,
} from "aws-cdk-lib";

const app = new App();
const stack = new Stack(app, "LeanLambdaHello");

const group = new logs.LogGroup(stack, "Logs", {
  retention: logs.RetentionDays.ONE_WEEK,
});

const role = new iam.Role(stack, "ExecutionRole", {
  assumedBy: new iam.ServicePrincipal("lambda.amazonaws.com"),
});
role.addToPolicy(
  new iam.PolicyStatement({
    actions: ["logs:CreateLogStream", "logs:PutLogEvents"],
    resources: [group.logGroupArn],
  }),
);

// Select with `-c arch=arm64`. The image and the function must use the same architecture.
const arch = app.node.tryGetContext("arch") ?? "x86_64";
if (arch !== "x86_64" && arch !== "arm64") {
  throw new Error(`arch must be x86_64 or arm64, not "${arch}"`);
}
const arm = arch === "arm64";

const fn = new lambda.DockerImageFunction(stack, "Hello", {
  code: lambda.DockerImageCode.fromImageAsset(
    path.resolve(__dirname, "../.."),
    {
      platform: arm
        ? assets.Platform.LINUX_ARM64
        : assets.Platform.LINUX_AMD64,
      ignoreMode: IgnoreMode.DOCKER,
    },
  ),
  architecture: arm ? lambda.Architecture.ARM_64 : lambda.Architecture.X86_64,
  timeout: Duration.seconds(15),
  memorySize: 1024,
  role,
  logGroup: group,
});

new CfnOutput(stack, "FunctionName", { value: fn.functionName });
