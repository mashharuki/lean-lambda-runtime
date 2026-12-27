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

const fn = new lambda.DockerImageFunction(stack, "Hello", {
  code: lambda.DockerImageCode.fromImageAsset(
    path.resolve(__dirname, "../.."),
    {
      platform: assets.Platform.LINUX_AMD64,
      ignoreMode: IgnoreMode.DOCKER,
    },
  ),
  architecture: lambda.Architecture.X86_64,
  timeout: Duration.seconds(15),
  memorySize: 1024,
  role,
  logGroup: group,
});

new CfnOutput(stack, "FunctionName", { value: fn.functionName });
