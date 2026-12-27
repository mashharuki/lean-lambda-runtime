import AwsLambda

open Lean AwsLambda

structure QueryParameters where
  name : Option String
  deriving FromJson

structure HttpApiEvent where
  version : String
  queryStringParameters : Option QueryParameters
  deriving FromJson

structure HttpApiHeaders where
  contentType : String

instance : ToJson HttpApiHeaders where
  toJson headers := Json.mkObj [("content-type", toJson headers.contentType)]

structure HttpApiResponse where
  statusCode : Nat
  headers : HttpApiHeaders
  body : String
  isBase64Encoded : Bool
  deriving ToJson

def jsonResponse (statusCode : Nat) (message : String) : HttpApiResponse :=
  { statusCode
    headers := { contentType := "application/json" }
    body := (Json.mkObj [("message", toJson message)]).compress
    isBase64Encoded := false }

def handler (event : HttpApiEvent) : IO HttpApiResponse := do
  if event.version != "2.0" then
    return jsonResponse 400 "Expected an HTTP API payload version 2.0."
  let name := ((event.queryStringParameters.bind (·.name)).getD "Lean").trimAscii.toString
  if name.isEmpty then
    return jsonResponse 400 "The name query parameter must not be blank."
  return jsonResponse 200 s!"Hello, {name}!"

def main : IO Unit := Lambda.run handler
