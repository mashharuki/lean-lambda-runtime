import AwsLambda
open Lean AwsLambda

structure Input where
  name : String
  deriving FromJson

def check (ok : Bool) (label : String) : IO Unit :=
  unless ok do throw <| IO.userError label

def main : IO Unit := do
  let ctx : Context := ⟨"abc", 123, "arn", none⟩
  let handler := fun (_ : Context) (r : Input) => pure r.name
  let .response json ← dispatch handler ctx "{\"name\":\"Lean\"}"
    | throw <| IO.userError "decode"
  check (json == toJson "Lean") "encode"
  for invalid in ["{", "{}", "{\"name\":1}"] do
    let .error "InvalidEvent" ← dispatch handler ctx invalid
      | throw <| IO.userError "invalid event accepted"
  let fail := fun (_ : Context) (_ : Input) => (throw (IO.userError "private") : IO String)
  let .error "HandlerError" ← dispatch fail ctx "{\"name\":\"Lean\"}"
    | throw <| IO.userError "handler failure"
  let calls ← IO.mkRef #[]
  let send : Transport := fun url _ => do
    calls.modify (·.push url)
    return { status := 202, headers := [], body := "" }
  let some api := RuntimeApi.ofAuthority "localhost:9001" send | throw <| IO.userError "authority"
  let failed ← try
    Lambda.serve (α := Input) (β := String) api (throw (IO.userError "private"))
    pure false
  catch _ => pure true
  check failed "init failure must exit"
  check ((← calls.get) == #[api.base ++ "init/error"]) "initialization error reporting"
  let reports ← IO.mkRef #[]
  let mock : Transport := fun url payload => do
    if payload.isNone then
      return { status := 200, headers := [("lambda-runtime-aws-request-id", "job-2"),
        ("lambda-runtime-deadline-ms", "350"), ("lambda-runtime-invoked-function-arn", "arn:test"),
        ("lambda-runtime-trace-id", "trace-2")], body := "{\"name\":\"Lean\"}" }
    reports.modify (·.push (url, payload))
    return { status := 202, headers := [], body := "" }
  let observed ← IO.mkRef (none : Option Context)
  let broken := fun (context : Context) (input : Input) => do
    observed.set (some context)
    fail context input
  Lambda.step { api with send := mock } broken
  let some seen ← observed.get | throw <| IO.userError "handler skipped"
  check (seen.requestId == "job-2" && seen.deadlineMs == 350 &&
    seen.invokedFunctionArn == "arn:test" && seen.traceId == some "trace-2") "metadata"
  check ((← reports.get) == #[(api.base ++ "invocation/job-2/error",
    some (errorJson "HandlerError").compress)]) "handler failure report"
  check (!(safeId "../x") && !(safeId "")) "unsafe id"
  check ((RuntimeApi.ofAuthority "x/a:80" send).isNone) "unsafe authority"
  check (← updateTrace "trace-one") "trace set"
  check ((← IO.getEnv "_X_AMZN_TRACE_ID") == some "trace-one") "trace propagation"
  check (← updateTrace "") "trace clear"
  check ((← IO.getEnv "_X_AMZN_TRACE_ID").isNone) "stale trace"
  IO.println "Unit tests passed"
