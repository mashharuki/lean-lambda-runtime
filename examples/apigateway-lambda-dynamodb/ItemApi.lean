import AwsLambda
import LeanLambdaExamples.DynamoDb

open Lean AwsLambda

private structure PathParameters where
  id : String
  deriving FromJson

private structure HttpEvent where
  version : String
  routeKey : String
  pathParameters : Option PathParameters
  body : Option String
  isBase64Encoded : Bool
  deriving FromJson

private structure PutBody where
  value : String
  deriving FromJson

private structure HttpResponse where
  statusCode : Nat
  headers : Json := Json.mkObj [("content-type", toJson "application/json")]
  body : String
  isBase64Encoded : Bool := false
  deriving ToJson

private def respond (statusCode : Nat) (body : Json) : HttpResponse :=
  { statusCode, body := body.compress }

private def message (status : Nat) (text : String) : HttpResponse :=
  respond status (Json.mkObj [("message", toJson text)])

private def readItem (client : DynamoDb.Client) (id : String) : IO HttpResponse := do
  match ← client.getItem id with
  | .ok (some item) => return respond 200 (toJson item)
  | .ok none => return message 404 "Item not found."
  | .error _ => return message 502 "Storage request failed."

private def writeItem (client : DynamoDb.Client) (id : String) (event : HttpEvent) :
    IO HttpResponse := do
  if event.isBase64Encoded then
    return message 400 "Send a JSON body as text."
  let some body := event.body | return message 400 "Send a JSON body with a string value."
  let .ok input := Json.parse body >>= fromJson? (α := PutBody)
    | return message 400 "Send a JSON body with a string value."
  if input.value.utf8ByteSize > 16 * 1024 then
    return message 413 "Value exceeds 16 KiB."
  let item : DynamoDb.Item := ⟨id, input.value⟩
  match ← client.putItem item with
  | .ok () => return respond 200 (toJson item)
  | .error _ => return message 502 "Storage request failed."

private def handler (client : DynamoDb.Client) (event : HttpEvent) : IO HttpResponse := do
  if event.version != "2.0" then
    return message 400 "Expected an HTTP API payload version 2.0."
  let some path := event.pathParameters | return message 400 "Missing item ID."
  if path.id.isEmpty || path.id.utf8ByteSize > 128 then
    return message 400 "Item ID must be between 1 and 128 UTF-8 bytes."
  match event.routeKey with
  | "GET /items/{id}" => readItem client path.id
  | "PUT /items/{id}" => writeItem client path.id event
  | _ => pure (message 404 "Route not found.")

def main : IO Unit :=
  Lambda.runWithInit do
    let client ← DynamoDb.Client.fromEnvironment
    return fun _ => handler client
