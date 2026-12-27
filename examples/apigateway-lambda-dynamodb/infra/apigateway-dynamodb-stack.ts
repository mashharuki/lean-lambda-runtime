import {
  aws_apigatewayv2 as apigateway,
  CfnOutput,
  aws_dynamodb as dynamodb,
  aws_apigatewayv2_integrations as integrations,
  Stack,
} from "aws-cdk-lib";
import type { Construct } from "constructs";
import { addSampleFunction } from "../../sample-function";

export class ApiGatewayDynamoDbStack extends Stack {
  constructor(scope: Construct, id: string) {
    super(scope, id);
    const table = new dynamodb.Table(this, "Items", {
      partitionKey: { name: "id", type: dynamodb.AttributeType.STRING },
      billingMode: dynamodb.BillingMode.PAY_PER_REQUEST,
    });
    const fn = addSampleFunction(this, "ItemsHandler", "itemapi");
    fn.addEnvironment("DYNAMODB_TABLE_NAME", table.tableName);
    table.grant(fn, "dynamodb:GetItem", "dynamodb:PutItem");

    const httpApi = new apigateway.HttpApi(this, "HttpApi");
    httpApi.addRoutes({
      path: "/items/{id}",
      methods: [apigateway.HttpMethod.GET, apigateway.HttpMethod.PUT],
      integration: new integrations.HttpLambdaIntegration(
        "ItemsIntegration",
        fn,
        {
          payloadFormatVersion: apigateway.PayloadFormatVersion.VERSION_2_0,
          // Allow concrete item paths on this API, including paths with a supplied ID.
          scopePermissionToRoute: false,
        },
      ),
    });
    new CfnOutput(this, "ItemsUrl", { value: `${httpApi.apiEndpoint}/items` });
    new CfnOutput(this, "TableName", { value: table.tableName });
  }
}
