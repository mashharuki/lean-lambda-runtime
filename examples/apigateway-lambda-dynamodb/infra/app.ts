import { App } from "aws-cdk-lib";
import { ApiGatewayDynamoDbStack } from "./apigateway-dynamodb-stack";

const app = new App();
new ApiGatewayDynamoDbStack(app, "LeanApiGatewayDynamoDb");
