#!/usr/bin/env bash
# Build a copy of the consumer template against this checkout and invoke it in the emulator.
# Usage: template-test.sh [linux/amd64|linux/arm64]
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
template="$repo/examples/template"
image=lean-lambda-template:local
platform=${1:-linux/amd64}

cmp "$repo/lean-toolchain" "$template/lean-toolchain" ||
  { echo "The template toolchain differs from the runtime toolchain" >&2; exit 1; }
grep -q '@ "v0.3.0"' "$template/lakefile.lean" ||
  { echo "The template must require the v0.3.0 tag" >&2; exit 1; }

work=$(mktemp -d)
container=
trap '[ -z "$container" ] || docker rm -f "$container" >/dev/null; rm -rf "$work"' EXIT
(cd "$template" && tar --exclude=.lake --exclude=node_modules --exclude=dist --exclude=cdk.out -cf - .) |
  tar -xf - -C "$work"
mkdir "$work/runtime"
(cd "$repo" && cp -R LICENSE lakefile.lean lake-manifest.json lean-toolchain lean "$work/runtime/")

# Test the code in this checkout instead of the released tag.
python3 - "$work/lakefile.lean" <<'PYTHON'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
text, count = re.subn(r'from git\s+"[^"]+" @ "[^"]+"', 'from "./runtime"', path.read_text())
if count != 1:
    sys.exit("Could not replace the git requirement")
path.write_text(text)
PYTHON

docker build --platform "$platform" --provenance=false -t "$image" "$work"
container=$(docker run --platform "$platform" -d -p 127.0.0.1::8080 "$image")
endpoint=$(docker port "$container" 8080/tcp)
for _ in {1..60}; do
  if curl -s -o /dev/null --max-time 1 "http://$endpoint/"; then break; fi
  sleep 1
done
curl -fsS --max-time 25 -d '{"name":"Lean"}' "http://$endpoint/2015-03-31/functions/function/invocations" |
  python3 -c 'import json,sys; assert json.load(sys.stdin) == {"message": "Hello, Lean!"}' ||
  { docker logs "$container"; exit 1; }
echo "The consumer template built and answered an invocation"
