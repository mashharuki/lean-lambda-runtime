import AwsLambda.Step

/-!
Properties of `stepWith`, the code that `Lambda.step` runs, observed through recording effects.
The handler and the trace update are arbitrary functions that return.
-/

namespace AwsLambda.Verification
open Lean

/-- What the recording effects have observed. -/
structure Log where
  posts : List Report := []
  traces : List String := []
  calls : List String := []

abbrev Rec := ExceptT IO.Error (StateM Log)

/-- A POST is recorded before it fails, as Lambda may have received it. -/
def recording (reply : Reply) (traceOk : String → Bool) (handler : Context → String → Outcome)
    (postError : Option IO.Error) : Effects Rec where
  next := pure reply
  trace value := do
    modify fun log => { log with traces := log.traces ++ [value] }
    pure (traceOk value)
  invoke ctx body := do
    modify fun log => { log with calls := log.calls ++ [body] }
    pure (handler ctx body)
  post r := do
    modify fun log => { log with posts := log.posts ++ [r] }
    match postError with
    | some e => throw e
    | none => pure ()

def observe (action : Rec Unit) (log : Log) : Except IO.Error Unit × Log :=
  action.run.run log

/-- The request ID that a reply can be answered under. -/
def requestId? (reply : Reply) : Option String :=
  (header? reply "lambda-runtime-aws-request-id").filter safeId

/-- A report addresses `id`, either as a response or as an error. -/
def Addresses (r : Report) (id : String) : Prop :=
  r.path = "invocation/" ++ id ++ "/response" ∨ r.path = "invocation/" ++ id ++ "/error"

theorem report_addresses (id : String) (headers) (outcome : Outcome) :
    Addresses (report id headers outcome) id := by
  unfold Addresses report
  cases outcome with
  | error kind => exact .inr (by simp [String.append_assoc])
  | response json =>
    by_cases h : json.compress.utf8ByteSize > maxResponseBytes
    · exact .inr (by simp [h, String.append_assoc])
    · exact .inl (by simp [h, String.append_assoc])

/-- The report that `recording` effects lead to for a usable request ID. -/
def expected (reply : Reply) (traceOk : String → Bool) (handler : Context → String → Outcome)
    (id : String) : Report :=
  let headers := (invocationId? reply).toList.map (("Lambda-Runtime-Invocation-Id", ·))
  report id headers <| match Context.fromReply id reply with
    | none => .error "InvalidContext"
    | some ctx =>
      if traceOk (ctx.traceId.getD "") then
        if eventTooLarge reply then .error "EventTooLarge" else handler ctx reply.body
      else .error "TraceSetupError"

/-- P1 and P3: a usable request ID gets exactly one POST attempt, to that ID, and a failed
attempt surfaces its error without a second one. -/
theorem postsExactlyOnce (reply : Reply) (traceOk handler postError log) (id : String)
    (h : requestId? reply = some id) :
    let after := observe (stepWith (recording reply traceOk handler postError)) log
    after.2.posts = log.posts ++ [expected reply traceOk handler id] ∧
      Addresses (expected reply traceOk handler id) id ∧
      after.1 = (match postError with | some e => .error e | none => .ok ()) := by
  obtain ⟨hid, hsafe⟩ := Option.filter_eq_some_iff.mp h
  refine ⟨?_, report_addresses .., ?_⟩ <;>
  · cases hctx : Context.fromReply id reply with
    | none => cases postError <;> simp [observe, stepWith, answer, classify, recording, expected,
        hid, hsafe, hctx] <;> rfl
    | some ctx =>
      cases ht : traceOk (ctx.traceId.getD "") <;> cases hl : eventTooLarge reply <;>
        cases postError <;>
        simp [observe, stepWith, answer, settle, classify, recording, expected,
          hid, hsafe, hctx, ht, hl] <;> rfl

/-- P2: without a usable request ID the step fails and nothing else happens. -/
theorem unusableIdDoesNothing (reply : Reply) (traceOk handler postError log)
    (h : requestId? reply = none) :
    let after := observe (stepWith (recording reply traceOk handler postError)) log
    after.2 = log ∧ ∃ e, after.1 = .error e := by
  unfold requestId? at h
  cases hid : header? reply "lambda-runtime-aws-request-id" with
  | none =>
    simp [observe, stepWith, answer, classify, recording, hid]
    exact ⟨rfl, _, rfl⟩
  | some id =>
    have hsafe : safeId id = false := by simpa [hid, Option.filter_some] using h
    simp [observe, stepWith, answer, classify, recording, hid, hsafe]
    exact ⟨rfl, _, rfl⟩

/-- P4: oversized events and invalid metadata never reach the handler. -/
theorem rejectedEventsSkipHandler (reply : Reply) (traceOk handler postError log)
    (h : eventTooLarge reply = true ∨ ∀ id, Context.fromReply id reply = none) :
    (observe (stepWith (recording reply traceOk handler postError)) log).2.calls = log.calls := by
  cases hid : header? reply "lambda-runtime-aws-request-id" with
  | none =>
    simp [observe, stepWith, answer, classify, recording, hid]
    rfl
  | some id =>
    cases hsafe : safeId id
    · simp [observe, stepWith, answer, classify, recording, hid, hsafe]
      rfl
    · cases hctx : Context.fromReply id reply with
      | none =>
        cases postError <;> simp [observe, stepWith, answer, classify, recording, hid, hsafe, hctx]
          <;> rfl
      | some ctx =>
        have hl : eventTooLarge reply = true := by
          cases h with
          | inl h => exact h
          | inr h => simp [h id] at hctx
        cases ht : traceOk (ctx.traceId.getD "") <;> cases postError <;>
          simp [observe, stepWith, answer, settle, classify, recording, hid, hsafe, hctx, ht, hl]
          <;> rfl

/-- P5: a response over the limit is reported as an error instead. -/
theorem oversizedResponseBecomesError (id : String) (headers) (json : Json)
    (h : json.compress.utf8ByteSize > maxResponseBytes) :
    report id headers (.response json) =
      ⟨"invocation/" ++ id ++ "/" ++ "error", errorJson "ResponseTooLarge", headers⟩ := by
  simp [report, h]

/-- P6: an accepted request ID cannot change the shape of the URL it is placed in. -/
theorem safeIdCharacters (id : String) (h : safeId id = true) (c : Char) (hc : c ∈ id.toList) :
    c ≠ '/' ∧ c ≠ '.' ∧ c ≠ '?' ∧ c ≠ '#' ∧ c ≠ '\r' ∧ c ≠ '\n' := by
  simp only [safeId, Bool.and_eq_true, List.all_eq_true] at h
  have ok := h.2 c hc
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩ <;> rintro rfl <;> revert ok <;> decide

/-- P6: an echoed invocation ID cannot start another header line. -/
theorem echoableIdCharacters (value : String) (h : echoableId value = true) (c : Char)
    (hc : c ∈ value.toList) : c ≠ '\r' ∧ c ≠ '\n' := by
  simp only [echoableId, Bool.and_eq_true, List.all_eq_true] at h
  have ok := h.2 c hc
  constructor <;> rintro rfl <;> revert ok <;> decide

/-- One poll as the environment presents it. -/
structure Poll where
  reply : Reply
  traceOk : String → Bool
  handler : Context → String → Outcome
  id : String

/-- P7: over any finite run of usable polls, the POSTs are exactly one report per poll, in order.
The unbounded `repeat` in `serve` is outside this statement. -/
theorem onePostPerPoll (polls : List Poll) (h : ∀ p ∈ polls, requestId? p.reply = some p.id)
    (log : Log) :
    let after := observe
      (polls.forM fun p => stepWith (recording p.reply p.traceOk p.handler none)) log
    after.2.posts = log.posts ++ polls.map (fun p => expected p.reply p.traceOk p.handler p.id) ∧
      after.1 = .ok () := by
  induction polls generalizing log with
  | nil => exact ⟨(List.append_nil _).symm, rfl⟩
  | cons p rest ih =>
    have one := postsExactlyOnce p.reply p.traceOk p.handler none log p.id (h p (by simp))
    obtain ⟨posts, _, ok⟩ := one
    have bind : ∀ (first then_ : Rec Unit), (observe first log).1 = .ok () →
        observe (first >>= fun _ => then_) log = observe then_ (observe first log).2 := by
      intro first then_ done
      unfold observe at done ⊢
      simp only [ExceptT.run_bind, StateT.run_bind]
      rcases result : first.run.run log with ⟨value, after⟩
      rw [result] at done
      cases done
      rfl
    have tail := ih (fun q hq => h q (by simp [hq]))
      (observe (stepWith (recording p.reply p.traceOk p.handler none)) log).2
    simp only [List.forM_eq_forM, List.forM_cons, List.map_cons] at tail ⊢
    rw [bind _ _ ok]
    refine ⟨?_, tail.2⟩
    rw [tail.1, posts]
    simp

end AwsLambda.Verification
