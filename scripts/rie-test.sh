#!/usr/bin/env bash
set -euo pipefail
container=$(docker run --memory=256m --memory-swap=256m --platform linux/amd64 -d -p 127.0.0.1::8080 "${1:-lean-lambda:local}")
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
echo "RIE passed warm invocations and a 6 MiB event under a 256 MiB container limit"
# Linux cgroup v2 records the combined peak of the emulator, runtime and curl.
docker exec "$container" sh -c 'if test -r /sys/fs/cgroup/memory.peak; then echo "Container peak (bytes): $(cat /sys/fs/cgroup/memory.peak)"; fi'
