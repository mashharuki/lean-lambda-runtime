import {
  aws_ecr_assets as assets,
  CfnOutput,
  Duration,
  aws_iam as iam,
  IgnoreMode,
  aws_lambda as lambda,
  aws_logs as logs,
  type Stack,
} from "aws-cdk-lib";
import * as path from "node:path";

/**
 * Sample Lambda Function CDK Stack
 * @param stack 
 * @param id 
 * @param executable 
 * @returns 
 */
export function addSampleFunction(
  stack: Stack,
  id: string,
  executable: "hello" | "apigateway" | "itemapi",
) {
  // Log Group
  const group = new logs.LogGroup(stack, "Logs", {
    retention: logs.RetentionDays.ONE_WEEK,
  });

  // Execution Role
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

  // Select with `-c arch=arm64`. The image and the function must use the same architecture.
  const arch = stack.node.tryGetContext("arch") ?? "x86_64";
  if (arch !== "x86_64" && arch !== "arm64") {
    throw new Error(`arch must be x86_64 or arm64, not "${arch}"`);
  }
  const arm = arch === "arm64";

  // Lambda Function
  const fn = new lambda.DockerImageFunction(stack, id, {
    code: lambda.DockerImageCode.fromImageAsset(
      path.resolve(__dirname, "../../../.."),
      {
        file: "docker/Dockerfile",
        platform: arm
          ? assets.Platform.LINUX_ARM64
          : assets.Platform.LINUX_AMD64,
        buildArgs: { LEAN_EXECUTABLE: executable },
        // Stage the same build inputs as a local Docker build.
        ignoreMode: IgnoreMode.DOCKER,
      },
    ),
    architecture: arm ? lambda.Architecture.ARM_64 : lambda.Architecture.X86_64,
    timeout: Duration.seconds(15),
    // Runs from 128 MiB with LEAN_STACK_SIZE_KB=8192 (set in the image). More memory also means more CPU.
    memorySize: 1024,
    role,
    logGroup: group,
  });

  // ====================================================================================
  // Outputs
  // ====================================================================================

  new CfnOutput(stack, "FunctionName", { value: fn.functionName });
  new CfnOutput(stack, "LogGroupName", { value: group.logGroupName });

  return fn;
}
