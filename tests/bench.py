#!/usr/bin/env python3
"""Checks scripts/aws-bench.py against a fake AWS CLI. No AWS access."""

import base64
import importlib.util
import json
import pathlib
import subprocess
import unittest
from unittest import mock

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "scripts" / "aws-bench.py"
spec = importlib.util.spec_from_file_location("aws_bench", SCRIPT)
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)

WARM = "REPORT RequestId: a\tDuration: 1.50 ms\tBilled Duration: 2 ms\tMemory Size: 128 MB\tMax Memory Used: 30 MB\t\n"
COLD = WARM.rstrip("\n") + "Init Duration: 210.25 ms\t\n"


class FakeAws:
    """Answers the CLI calls; a function is cold after each configuration change."""

    def __init__(self, broken_memory=None, architectures=None):
        self.architectures = architectures
        self.calls, self.memory, self.cold, self.broken = [], {}, {}, broken_memory

    def __call__(self, args):
        self.calls.append(args)
        command = args[1]
        name = args[args.index("--function-name") + 1]
        if command == "get-function-configuration":
            configuration = {"Role": "arn:aws:iam::000000000000:role/test"}
            if self.architectures:
                configuration["Architectures"] = self.architectures
            return configuration
        if command in ("create-function", "update-function-configuration"):
            self.memory[name] = int(args[args.index("--memory-size") + 1])
            self.cold[name] = True
        if command == "invoke":
            failed = self.memory[name] == self.broken
            log = COLD if self.cold[name] else WARM
            self.cold[name] = False
            result = {"LogResult": base64.b64encode(log.encode()).decode()}
            if failed:
                result["FunctionError"] = "Unhandled"
                result["Payload"] = {"errorType": "Runtime.ExitError", "errorMessage": "secret detail"}
            return result
        return {}


class BenchTest(unittest.TestCase):
    def test_parses_cold_and_warm_reports(self):
        self.assertEqual(bench.parse_report(COLD), {"duration_ms": 1.5, "max_memory_mb": 30.0, "init_ms": 210.25})
        self.assertNotIn("init_ms", bench.parse_report(WARM))
        self.assertIsNone(bench.parse_report("no report here"))

    def test_percentile_uses_nearest_rank(self):
        values = list(range(1, 21))
        self.assertEqual(bench.percentile(values, 50), 10)
        self.assertEqual(bench.percentile(values, 90), 18)
        self.assertEqual(bench.percentile([7], 90), 7)

    def test_measures_each_setting_and_removes_the_baseline(self):
        aws = FakeAws()
        results = bench.run(aws, "fn", [128], cold=3, warm=4, discard=2)
        self.assertEqual([r["name"] for r in results], ["lean-8192", "lean-1048576", "python"])
        for result in results:
            self.assertEqual((len(result["cold"]), len(result["warm"])), (3, 4))
            self.assertTrue(all("init_ms" in sample for sample in result["cold"]))
            self.assertTrue(all("init_ms" not in sample for sample in result["warm"]))
        self.assertEqual(aws.calls[-1][1], "delete-function")

    def test_baseline_uses_the_architecture_of_the_function(self):
        for architectures, expected in ((["arm64"], "arm64"), (["x86_64"], "x86_64"), (None, "x86_64")):
            aws = FakeAws(architectures=architectures)
            bench.run(aws, "fn", [128], cold=1, warm=1, discard=0)
            create = next(call for call in aws.calls if call[1] == "create-function")
            self.assertEqual(create[create.index("--architectures") + 1], expected)

    def test_records_a_failed_setting_without_its_message(self):
        results = bench.run(FakeAws(broken_memory=128), "fn", [128, 256], cold=1, warm=1, discard=0)
        self.assertEqual(results[0]["error"], "Runtime.ExitError")
        self.assertNotIn("secret", json.dumps(results))
        self.assertTrue(all("error" not in r for r in results if r["memory"] == 256))
        self.assertIn("failed (Runtime.ExitError)", bench.table(results))

    def test_removes_the_baseline_when_a_call_fails(self):
        aws = FakeAws()

        def interrupted(args):
            if args[1] == "invoke" and args[args.index("--function-name") + 1] != "fn":
                raise RuntimeError("throttled")
            return aws(args)

        with self.assertRaises(RuntimeError):
            bench.run(interrupted, "fn", [128], cold=1, warm=1, discard=0)
        self.assertEqual(aws.calls[-1][1], "delete-function")

    def test_cli_adapter_reads_the_error_payload_from_the_output_file(self):
        commands = []

        def fake_run(command, **options):
            commands.append(command)
            pathlib.Path(command[-1]).write_text('{"errorType": "Runtime.ExitError"}')
            return subprocess.CompletedProcess(command, 0, stdout='{"FunctionError": "Unhandled"}')

        with mock.patch.object(bench.subprocess, "run", fake_run):
            response = bench.aws_cli("ap-northeast-1")(["lambda", "invoke", "--function-name", "fn"])
        self.assertEqual(response["Payload"], {"errorType": "Runtime.ExitError"})
        self.assertIn("ap-northeast-1", commands[0])


if __name__ == "__main__":
    unittest.main()
