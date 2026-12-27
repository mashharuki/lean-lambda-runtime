namespace AwsLambda

structure Reply where
  status : Nat
  headers : List (String × String)
  body : String
  bodyTooLarge : Bool := false

/-- Arguments are the URL, the payload and extra request headers.
A missing payload requests the next event with GET. A JSON payload selects POST. -/
abbrev Transport := String → Option String → List (String × String) → IO Reply

/-- Maximum wire size of a buffered invocation event. -/
def maxEventBytes : Nat := 6 * 1024 * 1024

/-- Maximum UTF-8 size of a buffered invocation response. -/
def maxResponseBytes : Nat := 6 * 1024 * 1024

def curlTransport : Transport := fun url payload requestHeaders => do
  IO.FS.withTempFile fun _ headerFile => IO.FS.withTempFile fun _ bodyFile => do
    let mut args := #["-q", "--silent", "--noproxy", "*", "--globoff", "--proto", "=http",
      "--max-filesize", toString maxEventBytes, "--dump-header", headerFile.toString,
      "--output", bodyFile.toString, "--write-out", "%{http_code}"]
    for (name, value) in requestHeaders do
      args := args ++ #["--header", name ++ ": " ++ value]
    -- Lambda may freeze a waiting worker, so only terminal POSTs have a timeout.
    if payload.isSome then
      args := args ++ #["--max-time", "15", "--header", "Content-Type: application/json",
        "--header", "Expect:", "--data-binary", "@-"]
    let out ← IO.Process.output { cmd := "curl", args := args ++ #["--", url] } payload
    -- curl 8.4+ enforces this limit while receiving bodies without a Content-Length.
    -- Preserve poll headers on exit 63 so the loop can report the rejected event.
    let exceeded := out.exitCode == 63 && payload.isNone
    unless out.exitCode == 0 || exceeded do throw <| IO.userError "Runtime API transport failed"
    let some status := out.stdout.toNat? | throw <| IO.userError "Missing HTTP status"
    let raw ← IO.FS.readFile headerFile
    let headers := (raw.splitOn "\n").filterMap fun line => do
      let key :: rest@(_ :: _) := line.splitOn ":" | none
      return (key.toLower, (String.intercalate ":" rest).trimAscii.toString)
    let bodyTooLarge := exceeded || (← bodyFile.metadata).byteSize.toNat > maxEventBytes
    if bodyTooLarge && payload.isSome then throw <| IO.userError "Oversized acknowledgement"
    let body ← if bodyTooLarge || payload.isSome then pure "" else IO.FS.readFile bodyFile
    return { status, headers, body, bodyTooLarge }

end AwsLambda
