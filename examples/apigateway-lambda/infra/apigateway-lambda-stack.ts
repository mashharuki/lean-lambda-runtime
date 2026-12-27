import {
  aws_apigatewayv2 as apigateway,
  CfnOutput,
  aws_apigatewayv2_integrations as integrations,
  Stack,
} from "aws-cdk-lib";
import type { Construct } from "constructs";
import { addSampleFunction } from "../../sample-function";

export class ApiGatewayLambdaStack extends Stack {
  constructor(scope: Construct, id: string) {
    super(scope, id);
    const gatewayFunction = addSampleFunction(this, "Hello", "apigateway");
    const httpApi = new apigateway.HttpApi(this, "HttpApi");
    const helloPath = "/hello";
    httpApi.addRoutes({
      path: helloPath,
      methods: [apigateway.HttpMethod.GET],
      integration: new integrations.HttpLambdaIntegration(
        "LeanIntegration",
        gatewayFunction,
        {
          payloadFormatVersion: apigateway.PayloadFormatVersion.VERSION_2_0,
        },
      ),
    });
    new CfnOutput(this, "HelloUrl", {
      value: `${httpApi.apiEndpoint}${helloPath}`,
    });
  }
}
