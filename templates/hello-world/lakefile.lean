import Lake
open Lake DSL

package hello

require «lean-lambda-runtime» from git
  "https://github.com/mashharuki/lean-lambda-runtime.git" @ "v0.1.0"

@[default_target]
lean_exe hello where
  root := `Main
