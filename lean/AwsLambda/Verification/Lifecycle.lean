namespace AwsLambda.Verification

inductive State where
  | initializing | waiting | processing (requestId : String)
  | responding (requestId : String) (success : Bool) | failed | terminated

/-- Each constructor describes one allowed transition for a single sequential worker. -/
inductive Step : State → State → Prop where
  | ready : Step .initializing .waiting
  | poll : Step .waiting (.processing requestId)
  | finish : Step (.processing requestId) (.responding requestId success)
  | accepted : Step (.responding requestId success) .waiting
  | initFailure : Step .initializing .failed
  | pollFailure : Step .waiting .failed
  | ambiguousPost : Step (.responding requestId success) .failed
  | exit : Step .failed .terminated

/-- The modeled response carries the ID of the invocation being processed. -/
theorem responseId (h : Step (.processing received) (.responding sent result)) :
    received = sent := by cases h; rfl

theorem initializingCannotProcess : ¬ Step .initializing (.processing requestId) := by
  intro h
  cases h

end AwsLambda.Verification
