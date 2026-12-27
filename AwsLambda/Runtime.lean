import AwsLambda.RuntimeApi

namespace AwsLambda.Lambda
open Lean

/-- Poll for one event and report its outcome using the ID supplied by that poll. -/
def step [FromJson α] [ToJson β] (api : RuntimeApi) (handler : Context → α → IO β) : IO Unit := do
  let reply ← api.next
  let some id := header? reply "lambda-runtime-aws-request-id"
    | throw <| IO.userError "Missing or ambiguous request ID"
  unless safeId id do throw <| IO.userError "Unsafe request ID"
  -- A usable ID lets us report malformed metadata to the correct invocation.
  let outcome : Outcome ← do
    let some ctx := Context.fromReply id reply | pure (.error "InvalidContext")
    if ← updateTrace (ctx.traceId.getD "") then
      if reply.bodyTooLarge || reply.body.utf8ByteSize > maxEventBytes then
        pure (.error "EventTooLarge")
      else dispatch handler ctx reply.body
    else pure (.error "TraceSetupError")
  -- A failed POST may already have reached Lambda. Let the failure end the loop.
  let path := "invocation/" ++ id ++ "/"
  -- Derived from the reply so that reports for invalid metadata carry it too.
  let headers := (invocationId? reply).toList.map (("Lambda-Runtime-Invocation-Id", ·))
  match outcome with
  | .response json =>
    -- Lambda would reject the POST and the worker would exit, so report it as a failed invocation.
    if json.compress.utf8ByteSize > maxResponseBytes then
      api.post (path ++ "error") (errorJson "ResponseTooLarge") headers
    else api.post (path ++ "response") json headers
  | .error kind => api.post (path ++ "error") (errorJson kind) headers

/-- Prepare the handler once per worker and reuse it across sequential invocations. -/
def serve [FromJson α] [ToJson β] (api : RuntimeApi)
    (prepare : IO (Context → α → IO β)) : IO Unit := do
  let handler ← try prepare catch _ =>
    api.post "init/error" (errorJson "InitializationError")
    throw <| IO.userError "Handler initialization failed"
  repeat step api handler

/-- Use this entry point to initialize shared resources or access invocation metadata. -/
def runWithInit [FromJson α] [ToJson β] (prepare : IO (Context → α → IO β)) : IO Unit := do
  let authority ← IO.getEnv "AWS_LAMBDA_RUNTIME_API"
  let some api := authority.bind (RuntimeApi.ofAuthority · curlTransport)
    | throw <| IO.userError "Invalid AWS_LAMBDA_RUNTIME_API"
  serve api prepare

/-- Run a typed JSON handler using the Runtime API endpoint supplied by Lambda. -/
def run [FromJson α] [ToJson β] (handler : α → IO β) : IO Unit :=
  runWithInit (pure fun _ => handler)

end AwsLambda.Lambda
