import AwsLambda.Verification.Lifecycle
open AwsLambda.Verification

/-- info: 'AwsLambda.Verification.responseId' does not depend on any axioms -/
#guard_msgs in
#print axioms responseId

/-- info: 'AwsLambda.Verification.initializingCannotProcess' does not depend on any axioms -/
#guard_msgs in
#print axioms initializingCannotProcess
