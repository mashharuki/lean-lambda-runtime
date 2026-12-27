import { App, Stack } from "aws-cdk-lib";
import { addSampleFunction } from "../../sample-function";

const app = new App();
addSampleFunction(new Stack(app, "LeanLambda"), "Hello", "hello");
