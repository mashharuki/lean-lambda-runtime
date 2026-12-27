import AwsLambda.Handler

namespace AwsLambda
open Lean

structure RuntimeApi where
  base : String
  send : Transport

/-- Build the versioned endpoint from the host and port in AWS_LAMBDA_RUNTIME_API. -/
def RuntimeApi.ofAuthority (authority : String) (send : Transport) : Option RuntimeApi := do
  let [host, port] := authority.splitOn ":" | none
  guard (!host.isEmpty && host.toList.all (fun c => c.isAlphanum || c == '.' || c == '-'))
  let n ← port.toNat?
  guard (n > 0 && n ≤ 65535)
  return ⟨"http://" ++ authority ++ "/2018-06-01/runtime/", send⟩

def RuntimeApi.next (api : RuntimeApi) : IO Reply := do
  let reply ← api.send (api.base ++ "invocation/next") none []
  unless reply.status == 200 do throw <| IO.userError "Invocation poll failed"
  return reply

/-- Lambda acknowledges both response and error reports with HTTP 202. -/
def RuntimeApi.post (api : RuntimeApi) (path : String) (json : Json)
    (headers : List (String × String) := []) : IO Unit := do
  let reply ← api.send (api.base ++ path) (some json.compress) headers
  unless reply.status == 202 do throw <| IO.userError "Runtime API did not acknowledge POST"

def errorJson (kind : String) : Json :=
  Json.mkObj [("errorType", toJson kind), ("errorMessage", toJson kind)]

end AwsLambda
