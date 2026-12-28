import AwsLambda.Step

namespace AwsLambda.Lambda
open Lean

/-- Poll for one event and report its outcome using the ID supplied by that poll. -/
def step [FromJson α] [ToJson β] (api : RuntimeApi) (handler : Context → α → IO β) : IO Unit :=
  stepWith (m := IO)
    { next := api.next
      trace := updateTrace
      invoke := dispatch handler
      post := fun r => api.post r.path r.body r.headers }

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
  let send ← socketTransport
  let some api := authority.bind (RuntimeApi.ofAuthority · send)
    | throw <| IO.userError "Invalid AWS_LAMBDA_RUNTIME_API"
  serve api prepare

/-- Run a typed JSON handler using the Runtime API endpoint supplied by Lambda. -/
def run [FromJson α] [ToJson β] (handler : α → IO β) : IO Unit :=
  runWithInit (pure fun _ => handler)

end AwsLambda.Lambda
