import { App } from "aws-cdk-lib";
import { ApiGatewayLambdaStack } from "./apigateway-lambda-stack";

const app = new App();
new ApiGatewayLambdaStack(app, "LeanApiGateway");
