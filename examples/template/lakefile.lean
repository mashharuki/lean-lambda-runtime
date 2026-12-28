import Lake
open Lake DSL

package hello

require «lean-lambda-runtime» from git
  "https://github.com/mashharuki/lean-lambda-runtime.git" @ "v0.2.0"

@[default_target]
lean_exe hello where
  root := `Main
