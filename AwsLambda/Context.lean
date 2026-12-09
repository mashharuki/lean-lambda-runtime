import AwsLambda.Http

namespace AwsLambda

/-- Metadata for one invocation. The deadline is expressed in Unix epoch milliseconds. -/
structure Context where
  requestId : String
  deadlineMs : Nat
  invokedFunctionArn : String
  traceId : Option String
  deriving Repr

/-- Accept one value for a normalized header name. Duplicate values are ambiguous. -/
def header? (reply : Reply) (name : String) : Option String :=
  match reply.headers.filter (·.1 == name) with
  | [(_, value)] => some value
  | _ => none

/-- Restrict the request ID to characters safe in a single URL path segment. -/
def safeId (s : String) : Bool :=
  !s.isEmpty && s.length ≤ 256 && s.toList.all (fun c => c.isAlphanum || c == '-' || c == '_')

def Context.fromReply (id : String) (reply : Reply) : Option Context := do
  let deadlineMs ← (← header? reply "lambda-runtime-deadline-ms").toNat?
  let invokedFunctionArn ← header? reply "lambda-runtime-invoked-function-arn"
  guard (!invokedFunctionArn.isEmpty)
  return {
    requestId := id
    deadlineMs
    invokedFunctionArn
    traceId := header? reply "lambda-runtime-trace-id" }

/-- An empty value clears the previous invocation’s process-wide trace ID. -/
@[extern "lambda_update_trace"]
opaque updateTrace (value : @& String) : IO Bool

end AwsLambda
