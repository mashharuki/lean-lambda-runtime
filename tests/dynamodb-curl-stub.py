#!/usr/bin/env python3
"""Capture DynamoDB requests from the sample while forwarding Lambda Runtime API traffic."""
import json
import os
import sys
from pathlib import Path

args = sys.argv[1:]
if args[-1].startswith("http://127.0.0.1:"):
    os.execv(os.environ["REAL_CURL"], [os.environ["REAL_CURL"], *args])


def argument(option):
    return args[args.index(option) + 1]


assert args[-1] == "https://dynamodb.us-east-1.amazonaws.com/"
assert argument("--proto") == "=https"
assert argument("--aws-sigv4") == "aws:amz:us-east-1:dynamodb"
assert argument("--expand-user") == "{{AWS_ACCESS_KEY_ID}}:{{AWS_SECRET_ACCESS_KEY}}"
assert argument("--expand-header") == "X-Amz-Security-Token: {{AWS_SESSION_TOKEN}}"
assert argument("--data-binary") == "@-"
for name in ("AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_SESSION_TOKEN"):
    assert "%" + name in args
    assert all(os.environ[name] not in arg for arg in args)

headers = [args[i + 1] for i, arg in enumerate(args) if arg == "--header"]
assert "Content-Type: application/x-amz-json-1.0" in headers
target = next(header for header in headers if header.startswith("X-Amz-Target: "))
prefix, operation = target.rsplit(".", 1)
assert prefix == "X-Amz-Target: DynamoDB_20120810"
body = json.load(sys.stdin)
assert body["TableName"] == "TestItems"
data_dir = Path(__file__).parent
items_file = data_dir / "items.json"
items = json.loads(items_file.read_text()) if items_file.exists() else {}

if operation == "PutItem":
    item = body["Item"]
    item_id = item["id"]["S"]
    assert set(item) == {"id", "value"}
    assert isinstance(item["value"]["S"], str)
    items[item_id] = item
    items_file.write_text(json.dumps(items))
    response = {}
else:
    assert operation == "GetItem"
    assert body["ConsistentRead"] is True
    item_id = body["Key"]["id"]["S"]
    response = {"Item": items[item_id]} if item_id in items else {}

requests_file = data_dir / "requests.json"
requests = json.loads(requests_file.read_text()) if requests_file.exists() else []
requests.append([operation, item_id])
requests_file.write_text(json.dumps(requests))
status = 200
if item_id == "rejected":
    status = 400
    response = {"message": "Backend details must stay private."}
elif item_id == "invalid-reply":
    response = {"Item": {"id": {"N": "123"}}}
Path(argument("--output")).write_text(json.dumps(response))
print(status, end="")
