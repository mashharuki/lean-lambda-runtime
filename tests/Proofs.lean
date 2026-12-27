import AwsLambda.Verification.Lifecycle
import AwsLambda.Verification.Step
open AwsLambda.Verification

/-- info: 'AwsLambda.Verification.responseId' does not depend on any axioms -/
#guard_msgs in
#print axioms responseId

/-- info: 'AwsLambda.Verification.initializingCannotProcess' does not depend on any axioms -/
#guard_msgs in
#print axioms initializingCannotProcess

/-- info: 'AwsLambda.Verification.report_addresses' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms report_addresses

/-- info: 'AwsLambda.Verification.postsExactlyOnce' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms postsExactlyOnce

/-- info: 'AwsLambda.Verification.unusableIdDoesNothing' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms unusableIdDoesNothing

/-- info: 'AwsLambda.Verification.rejectedEventsSkipHandler' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms rejectedEventsSkipHandler

/-- info: 'AwsLambda.Verification.oversizedResponseBecomesError' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms oversizedResponseBecomesError

/-- info: 'AwsLambda.Verification.safeIdCharacters' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms safeIdCharacters

/-- info: 'AwsLambda.Verification.echoableIdCharacters' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms echoableIdCharacters

/-- info: 'AwsLambda.Verification.onePostPerPoll' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms onePostPerPoll
