import Lake
open Lake DSL System

package «lean-lambda-runtime» where
  leanOptions := #[
    ⟨`linter.all, true⟩,
    ⟨`linter.missingDocs, false⟩,
    ⟨`warningAsError, true⟩
  ]

input_file traceSource where
  path := "AwsLambda/trace.c"

target traceObject pkg : FilePath := do
  let src ← traceSource.fetch
  let flags := #["-I", (← getLeanIncludeDir).toString, "-fPIC"]
  buildO (pkg.buildDir / "native" / "trace.o") src flags #[] (← getLeanc)

@[default_target]
lean_lib AwsLambda where
  moreLinkObjs := #[traceObject]

@[default_target]
lean_exe hello where
  srcDir := "examples/hello-world"
  root := `Main

lean_exe unit where
  srcDir := "tests"
  root := `Unit
