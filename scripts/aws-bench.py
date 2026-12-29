#!/usr/bin/env python3
"""Measure cold starts, warm duration and memory of a deployed Lean function.

Changes the memory and environment of the given function, and creates a temporary
Python function (same execution role) as a baseline, which it deletes on exit.
Use a throwaway deployment: the function's settings are left changed.
"""

import argparse
import base64
import datetime
import json
import math
import pathlib
import subprocess
import tempfile
import uuid
import zipfile

# Lean's own default is 1 GiB, so the second setting is the runtime without the fix.
STACK_SIZES_KB = ("8192", "1048576")
PAYLOAD = '{"name":"Lean"}'
PYTHON_HANDLER = 'def handler(event, context):\n    return {"message": "Hello, " + event["name"] + "!"}\n'
FIELDS = {"Duration": "duration_ms", "Max Memory Used": "max_memory_mb", "Init Duration": "init_ms"}


def parse_report(log):
    """Return the numbers of the last REPORT line in a log tail, or None."""
    lines = [line for line in log.splitlines() if line.startswith("REPORT ")]
    if not lines:
        return None
    sample = {}
    for field in lines[-1].split("\t"):
        key, _, value = field.partition(": ")
        if key in FIELDS:
            sample[FIELDS[key]] = float(value.split()[0])
    return sample


def percentile(values, percent):
    ordered = sorted(values)
    return ordered[max(0, math.ceil(percent / 100 * len(ordered)) - 1)]


class Failed(Exception):
    """The function could not serve an invocation. Carries only the error type."""


def invoke(aws, name):
    response = aws(["lambda", "invoke", "--function-name", name, "--payload", PAYLOAD, "--log-type", "Tail"])
    if "FunctionError" in response:
        raise Failed(response.get("Payload", {}).get("errorType", response["FunctionError"]))
    sample = parse_report(base64.b64decode(response["LogResult"]).decode(errors="replace"))
    if sample is None:
        raise RuntimeError(f"no REPORT line in the log of {name}")
    return sample


def restart(aws, name, memory, variables):
    """Apply new settings, which also discards every running environment."""
    environment = {"Variables": {**variables, "BENCH_NONCE": uuid.uuid4().hex}}
    aws(["lambda", "update-function-configuration", "--function-name", name,
         "--memory-size", str(memory), "--environment", json.dumps(environment)])
    aws(["lambda", "wait", "function-updated-v2", "--function-name", name])


def measure(aws, name, memory, variables, cold, warm, discard):
    samples = {"cold": [], "warm": []}
    try:
        for attempt in range(discard + cold):
            restart(aws, name, memory, variables)
            sample = invoke(aws, name)
            if "init_ms" not in sample:
                raise RuntimeError(f"expected a cold start from {name}")
            if attempt >= discard:
                samples["cold"].append(sample)
        for _ in range(warm * 2):
            if len(samples["warm"]) == warm:
                break
            sample = invoke(aws, name)
            if "init_ms" not in sample:
                samples["warm"].append(sample)
    except Failed as failure:
        samples["error"] = str(failure)
    return samples


def run(aws, function, memories, cold, warm, discard, progress=lambda message: None):
    configuration = aws(["lambda", "get-function-configuration", "--function-name", function])
    role = configuration["Role"]
    architecture = configuration.get("Architectures", ["x86_64"])[0]
    baseline = function[:51] + "-bench-python"
    results = []

    def record(label, name, memory, variables):
        progress(f"{label} at {memory} MiB")
        results.append({"name": label, "memory": memory,
                        **measure(aws, name, memory, variables, cold, warm, discard)})

    for memory in memories:
        for size in STACK_SIZES_KB:
            record(f"lean-{size}", function, memory, {"LEAN_STACK_SIZE_KB": size})

    with tempfile.TemporaryDirectory() as directory:
        archive = pathlib.Path(directory, "python.zip")
        with zipfile.ZipFile(archive, "w") as bundle:
            entry = zipfile.ZipInfo("index.py")
            entry.external_attr = 0o644 << 16
            bundle.writestr(entry, PYTHON_HANDLER)
        aws(["lambda", "create-function", "--function-name", baseline, "--runtime", "python3.13",
             "--handler", "index.handler", "--role", role, "--architectures", architecture,
             "--timeout", "15", "--memory-size", str(memories[0]), "--zip-file", f"fileb://{archive}"])
        try:
            aws(["lambda", "wait", "function-active-v2", "--function-name", baseline])
            for memory in memories:
                record("python", baseline, memory, {})
        finally:
            aws(["lambda", "delete-function", "--function-name", baseline])
    return results


def table(results):
    lines = ["| Setting | Memory MiB | Init p50 / p90 ms | Warm p50 / p90 ms | Max memory MB |",
             "|---|---|---|---|---|"]
    for result in results:
        head = f"| {result['name']} | {result['memory']} |"
        if "error" in result:
            lines.append(f"{head} failed ({result['error']}) | - | - |")
            continue
        init = [sample["init_ms"] for sample in result["cold"]]
        duration = [sample["duration_ms"] for sample in result["warm"]]
        peak = max(sample["max_memory_mb"] for sample in result["cold"] + result["warm"])
        lines.append(f"{head} {percentile(init, 50):.1f} / {percentile(init, 90):.1f} | "
                     f"{percentile(duration, 50):.2f} / {percentile(duration, 90):.2f} | {peak:.0f} |")
    return "\n".join(lines)


def aws_cli(region):
    def call(args):
        command = ["aws", *args, "--region", region, "--output", "json"]
        with tempfile.TemporaryDirectory() as directory:
            payload = pathlib.Path(directory, "payload")
            if args[1] == "invoke":
                command += ["--cli-binary-format", "raw-in-base64-out", str(payload)]
            done = subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True)
            response = json.loads(done.stdout) if done.stdout.strip() else {}
            if "FunctionError" in response:
                response["Payload"] = json.loads(payload.read_text())
        return response

    return call


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--function", required=True, help="name of the deployed Lean function")
    parser.add_argument("--region", required=True)
    parser.add_argument("--memory", type=int, nargs="+", default=[128, 256, 512, 1024])
    parser.add_argument("--cold", type=int, default=20)
    parser.add_argument("--warm", type=int, default=50)
    parser.add_argument("--discard", type=int, default=2, help="cold starts to drop while images are cached")
    parser.add_argument("--out", type=pathlib.Path, required=True, help="JSON file for the raw samples")
    args = parser.parse_args()

    started = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")
    results = run(aws_cli(args.region), args.function, args.memory, args.cold, args.warm,
                  args.discard, progress=lambda message: print(message, flush=True))
    args.out.write_text(json.dumps({"started": started, "region": args.region, "results": results}, indent=1))
    print(table(results))


if __name__ == "__main__":
    main()
