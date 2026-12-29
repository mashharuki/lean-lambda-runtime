#!/usr/bin/env bash
set -euo pipefail
image=${1:-lean-lambda:local}
platform=$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image")
container=$(docker run --memory=256m --memory-swap=256m --platform "$platform" -d -p 127.0.0.1::8080 "$image")
trap 'docker rm -f "$container" >/dev/null' EXIT
endpoint=$(docker port "$container" 8080/tcp)
for _ in {1..60}; do
  if curl -s -o /dev/null --max-time 1 "http://$endpoint/"; then break; fi
  sleep 1
done
for name in Lean Again; do
  curl -fsS --max-time 25 -d "{\"name\":\"$name\"}" \
    "http://$endpoint/2015-03-31/functions/function/invocations" |
    python3 -c 'import json,sys; assert json.load(sys.stdin) == {"message": f"Hello, {sys.argv[1]}!"}' "$name" ||
    { docker logs "$container"; exit 1; }
done
# Keep the response small while exercising the full input allowance.
large_event() {
  python3 - <<'PYTHON'
import json
import sys

event = {"name": "Lean", "pad": ""}
event["pad"] = "x" * (6 * 1024 * 1024 - len(json.dumps(event)))
sys.stdout.write(json.dumps(event))
PYTHON
}
large_event |
  curl -fsS --max-time 30 --data-binary @- "http://$endpoint/2015-03-31/functions/function/invocations" |
  python3 -c 'import json,sys; assert json.load(sys.stdin) == {"message": "Hello, Lean!"}' ||
  { docker logs --tail 10 "$container"; exit 1; }
# A deeply nested event must be rejected without overflowing the smaller thread stacks.
python3 -c 'print("{\"name\":\"Lean\",\"pad\":" + "[" * 500000 + "]" * 500000 + "}", end="")' |
  curl -fsS --max-time 30 --data-binary @- "http://$endpoint/2015-03-31/functions/function/invocations" |
  python3 -c 'import json,sys; assert json.load(sys.stdin)["errorType"] == "InvalidEvent"' ||
  { docker logs --tail 10 "$container"; exit 1; }
# Lean reserves 1 GiB per thread by default, which small Lambda functions refuse.
# One 1 GiB region is expected: the allocator's arena.
docker exec "$container" bash -c '
  for p in /proc/[0-9]*; do
    [ "$(tr "\0" " " < $p/cmdline 2>/dev/null)" = "/var/runtime/bootstrap " ] || continue
    large=0
    while read -r range _; do
      [ $((0x${range#*-} - 0x${range%-*})) -ge 1073741824 ] && large=$((large + 1))
    done < $p/maps
    echo "Mappings of 1 GiB or more: $large"
    [ $large -le 1 ]
    exit
  done
  echo "Runtime process not found" >&2
  exit 1'
echo "RIE passed warm invocations and a 6 MiB event under a 256 MiB container limit"
# Linux cgroup v2 records the combined peak of the emulator, runtime and curl.
docker exec "$container" sh -c 'if test -r /sys/fs/cgroup/memory.peak; then echo "Container peak (bytes): $(cat /sys/fs/cgroup/memory.peak)"; fi'
