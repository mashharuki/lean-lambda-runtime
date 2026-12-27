import AwsLambda

open Lean AwsLambda

structure Request where
  name : String
  deriving FromJson

structure Response where
  message : String
  deriving ToJson

def handler (req : Request) : IO Response :=
  pure { message := s!"Hello, {req.name}!" }

def main : IO Unit := Lambda.run handler
