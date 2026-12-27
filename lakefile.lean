import Lake
open Lake DSL System

package «lean-lambda-runtime» where
  leanOptions := #[
    ⟨`linter.all, true⟩,
    ⟨`linter.missingDocs, false⟩
  ]

input_file traceSource where
  path := "lean/AwsLambda/trace.c"

target traceObject pkg : FilePath := do
  let src ← traceSource.fetch
  let flags := #["-I", (← getLeanIncludeDir).toString, "-fPIC"]
  buildO (pkg.buildDir / "native" / "trace.o") src flags #[] (← getLeanc)

@[default_target]
lean_lib AwsLambda where
  srcDir := "lean"
  moreLinkObjs := #[traceObject]

@[default_target]
lean_exe hello where
  srcDir := "examples/hello-world"
  root := `Main

@[default_target]
lean_exe apigateway where
  srcDir := "examples/apigateway-lambda"
  root := `ApiGateway

-- Namespaced so that dependents can define their own `DynamoDb` module.
lean_lib LeanLambdaExamples where
  srcDir := "examples/apigateway-lambda-dynamodb"
  roots := #[`LeanLambdaExamples.DynamoDb]

@[default_target]
lean_exe itemapi where
  srcDir := "examples/apigateway-lambda-dynamodb"
  root := `ItemApi

lean_exe unit where
  srcDir := "tests"
  root := `Unit
