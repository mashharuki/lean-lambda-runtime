import AwsLambda.Http
import Lean.Data.Json

namespace DynamoDb
open Lean

structure Item where
  id : String
  value : String
  deriving ToJson

private structure StringAttribute where
  S : String
  deriving ToJson, FromJson

private structure ItemAttributes where
  id : StringAttribute
  value : StringAttribute
  deriving ToJson, FromJson

private structure PutRequest where
  TableName : String
  Item : ItemAttributes
  deriving ToJson

private structure ItemKey where
  id : StringAttribute
  deriving ToJson

private structure GetRequest where
  TableName : String
  Key : ItemKey
  ConsistentRead : Bool := true
  deriving ToJson

private structure GetResponse where
  Item : Option ItemAttributes
  deriving FromJson

private inductive Operation where
  | getItem
  | putItem

private def Operation.target : Operation → String
  | .getItem => "DynamoDB_20120810.GetItem"
  | .putItem => "DynamoDB_20120810.PutItem"

inductive Error where
  | transport
  | rejected (status : Nat)
  | invalidResponse

private abbrev Transport := Operation → Json → IO (Except Error String)

structure Client where
  private mk ::
  private table : String
  private send : Transport

private def curlTransport (region : String) : Transport := fun operation payload => do
  let suffix := if region.startsWith "cn-" then "amazonaws.com.cn" else "amazonaws.com"
  let url := s!"https://dynamodb.{region}.{suffix}/"
  try
    IO.FS.withTempFile fun _ outputFile => do
      -- curl expands the execution-role credentials inside the child process.
      let args := #["-q", "--silent", "--noproxy", "*", "--globoff", "--proto", "=https",
        "--connect-timeout", "3", "--max-time", "8", "--max-filesize",
        toString AwsLambda.maxEventBytes, "--output", outputFile.toString,
        "--write-out", "%{http_code}", "--aws-sigv4", s!"aws:amz:{region}:dynamodb",
        "--variable", "%AWS_ACCESS_KEY_ID", "--variable", "%AWS_SECRET_ACCESS_KEY",
        "--variable", "%AWS_SESSION_TOKEN",
        "--expand-user", "{{AWS_ACCESS_KEY_ID}}:{{AWS_SECRET_ACCESS_KEY}}",
        "--expand-header", "X-Amz-Security-Token: {{AWS_SESSION_TOKEN}}",
        "--header", "Content-Type: application/x-amz-json-1.0",
        "--header", s!"X-Amz-Target: {operation.target}", "--data-binary", "@-", "--", url]
      let out ← IO.Process.output { cmd := "curl", args } (some payload.compress)
      let some status := out.stdout.toNat? | return .error .transport
      if out.exitCode != 0 then return .error .transport
      if status != 200 then return .error (.rejected status)
      return .ok (← IO.FS.readFile outputFile)
  catch _ =>
    return .error .transport

def Client.fromEnvironment : IO Client := do
  let some table ← IO.getEnv "DYNAMODB_TABLE_NAME"
    | throw (IO.userError "Missing DynamoDB table name")
  let some region ← IO.getEnv "AWS_REGION"
    | throw (IO.userError "Missing AWS region")
  if table.isEmpty then throw (IO.userError "Missing DynamoDB table name")
  let validRegionChar := fun c => ('a' ≤ c && c ≤ 'z') || ('0' ≤ c && c ≤ '9') || c == '-'
  unless !region.isEmpty && region.length ≤ 63 && region.toList.all validRegionChar do
    throw (IO.userError "Invalid AWS region")
  return ⟨table, curlTransport region⟩

def Client.putItem (client : Client) (item : Item) : IO (Except Error Unit) := do
  let request : PutRequest := { TableName := client.table, Item := ⟨⟨item.id⟩, ⟨item.value⟩⟩ }
  return (← client.send .putItem (toJson request)).map fun _ => ()

def Client.getItem (client : Client) (id : String) : IO (Except Error (Option Item)) := do
  let request : GetRequest := { TableName := client.table, Key := ⟨⟨id⟩⟩ }
  match ← client.send .getItem (toJson request) with
  | .error error => return .error error
  | .ok body =>
    match Json.parse body >>= fromJson? (α := GetResponse) with
    | .error _ => return .error .invalidResponse
    | .ok result => return .ok (result.Item.map fun item => ⟨item.id.S, item.value.S⟩)

end DynamoDb
