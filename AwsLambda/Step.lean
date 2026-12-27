import AwsLambda.RuntimeApi

/-!
One invocation, written against abstract effects. `Lambda.step` runs this code with `IO`,
and `AwsLambda.Verification.Step` proves properties of the same code with recording effects.
-/

namespace AwsLambda
open Lean

/-- What a poll reply calls for, before any effect runs. -/
inductive Decision where
  | fatal (message : String)
  | reject (id : String) (headers : List (String × String)) (kind : String)
  | invoke (id : String) (headers : List (String × String)) (ctx : Context)

/-- Without a usable request ID there is no invocation to report to. -/
def classify (reply : Reply) : Decision :=
  match header? reply "lambda-runtime-aws-request-id" with
  | none => .fatal "Missing or ambiguous request ID"
  | some id =>
    if safeId id then
      -- Derived from the reply so that reports for invalid metadata carry it too.
      let headers := (invocationId? reply).toList.map (("Lambda-Runtime-Invocation-Id", ·))
      match Context.fromReply id reply with
      | none => .reject id headers "InvalidContext"
      | some ctx => .invoke id headers ctx
    else .fatal "Unsafe request ID"

def eventTooLarge (reply : Reply) : Bool :=
  reply.bodyTooLarge || reply.body.utf8ByteSize > maxEventBytes

/-- A terminal POST relative to the Runtime API base URL. -/
structure Report where
  path : String
  body : Json
  headers : List (String × String)

def report (id : String) (headers : List (String × String)) (outcome : Outcome) : Report :=
  let path := "invocation/" ++ id ++ "/"
  match outcome with
  | .response json =>
    -- Lambda would reject the POST and the worker would exit, so report it as a failed invocation.
    if json.compress.utf8ByteSize > maxResponseBytes then
      ⟨path ++ "error", errorJson "ResponseTooLarge", headers⟩
    else ⟨path ++ "response", json, headers⟩
  | .error kind => ⟨path ++ "error", errorJson kind, headers⟩

/-- Everything one invocation does to the outside world. -/
structure Effects (m : Type → Type) where
  next : m Reply
  trace : String → m Bool
  invoke : Context → String → m Outcome
  post : Report → m Unit

variable {m : Type → Type} [Monad m]

/-- Run the handler for a request with valid metadata. -/
def settle (fx : Effects m) (reply : Reply) (ctx : Context) : m Outcome := do
  if ← fx.trace (ctx.traceId.getD "") then
    if eventTooLarge reply then pure (.error "EventTooLarge")
    else fx.invoke ctx reply.body
  else pure (.error "TraceSetupError")

/-- Decide on the single report for a poll reply. -/
def answer [MonadExceptOf IO.Error m] (fx : Effects m) (reply : Reply) : m Report :=
  match classify reply with
  | .fatal message => throw (IO.userError message)
  | .reject id headers kind => pure (report id headers (.error kind))
  | .invoke id headers ctx => return report id headers (← settle fx reply ctx)

/-- Poll once and report once. A failed POST may already have reached Lambda, so
nothing here catches it or posts again. -/
def stepWith [MonadExceptOf IO.Error m] (fx : Effects m) : m Unit := do
  let reply ← fx.next
  let terminal ← answer fx reply
  fx.post terminal

end AwsLambda
