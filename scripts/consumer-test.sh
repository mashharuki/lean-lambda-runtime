#!/usr/bin/env bash
# A dependent project may define its own modules without colliding with our samples.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cp "$repo/lean-toolchain" "$work/"
printf 'import AwsLambda\nimport DynamoDb\n\ndef main : IO Unit := IO.println s!"{DynamoDb.consumerOwned}"\n' > "$work/Main.lean"
cat > "$work/lakefile.lean" <<LAKE
import Lake
open Lake DSL

package consumer

require «lean-lambda-runtime» from "$repo"

lean_lib DynamoDb

@[default_target]
lean_exe hello where
  root := \`Main
LAKE
echo 'def DynamoDb.consumerOwned : Nat := 1' > "$work/DynamoDb.lean"
(cd "$work" && lake build hello DynamoDb)
echo "A consumer with its own modules builds"
