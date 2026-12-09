import Lean.Data.Json
import AwsLambda.Context

namespace AwsLambda
open Lean

inductive Outcome where
  | response (json : Json)
  | error (kind : String)

/-- Decode before calling application code. Static error kinds keep payloads and exception text private. -/
def dispatch [FromJson α] [ToJson β] (handler : Context → α → IO β)
    (ctx : Context) (body : String) : IO Outcome := do
  match Json.parse body >>= fromJson? with
  | .error _ => return .error "InvalidEvent"
  | .ok value =>
    try return .response (toJson (← handler ctx value))
    catch _ => return .error "HandlerError"

end AwsLambda
