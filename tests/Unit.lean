import AwsLambda
open Lean AwsLambda

structure Input where
  name : String
  deriving FromJson

def check (ok : Bool) (label : String) : IO Unit :=
  unless ok do throw <| IO.userError label

abbrev Feed := StateT (List ByteArray) (Except IO.Error)

def recvFeed : Feed (Option ByteArray) := do
  match ← get with
  | [] => return none
  | chunk :: rest => set rest; return some chunk

/-- Split the wire text into pieces of `size` bytes. -/
def pieces (text : String) (size : Nat) : List ByteArray :=
  let bytes := text.toUTF8
  (List.range ((bytes.size + size - 1) / size)).map fun i => bytes.extract (i * size) ((i + 1) * size)

def parse (text : String) (size : Nat) (limit := 16) : Option (Wire.Response × Nat) :=
  match (Wire.readResponse recvFeed limit).run (pieces text size) with
  | .ok (response, rest) => some (response, rest.length)
  | .error _ => none

def wireTests : IO Unit := do
  let head := "HTTP/1.1 200 OK\r\nX-Id:  a:b \r\n"
  let framed := [(head ++ "Content-Length: 5\r\n\r\nhello", true),
    (head ++ "Transfer-Encoding: chunked\r\n\r\n2;x=y\r\nhe\r\n3\r\nllo\r\n0\r\nT: 1\r\n\r\n", true),
    (head ++ "\r\nhello", false),
    ("HTTP/1.0 200 OK\r\nX-Id: a:b\r\nContent-Length: 5\r\n\r\nhello", false),
    (head ++ "Connection: close\r\nContent-Length: 5\r\n\r\nhello", false)]
  for (text, reusable) in framed do
    for size in [1, 2, 3, 7, 1000] do
      let some (r, _) := parse text size | throw <| IO.userError s!"rejected {size}: {text}"
      check (r.status == 200 && r.body == "hello".toUTF8 && !r.bodyTooLarge &&
        r.reusable == reusable && r.headers.lookup "x-id" == some "a:b") s!"parse {size}: {text}"
  for text in [head ++ "Content-Length: 17\r\n\r\nx",
      head ++ "Transfer-Encoding: chunked\r\n\r\n11\r\n",
      head ++ "Transfer-Encoding: chunked\r\n\r\n9\r\n123456789\r\n9\r\n",
      head ++ "\r\n12345678901234567"] do
    let some (r, _) := parse text 1000 | throw <| IO.userError s!"rejected: {text}"
    check (r.bodyTooLarge && !r.reusable && r.body.isEmpty && r.headers.lookup "x-id" == some "a:b")
      s!"limit: {text}"
  let some (exact, _) := parse (head ++ "Content-Length: 16\r\n\r\n1234567890123456") 3
    | throw <| IO.userError "exact limit"
  check (!exact.bodyTooLarge && exact.body.size == 16) "exact limit"
  let chunked := head ++ "Transfer-Encoding: chunked\r\n\r\n"
  for text in ["", "HTTP/1.1 200 OK\r\n", "nonsense\r\n\r\n", "HTTP/1.1 2x0 OK\r\n\r\n",
      head ++ "Content-Length: 5\r\n\r\nhi", head ++ "Content-Length: 1_0\r\n\r\n",
      head ++ "Content-Length: 1\r\nContent-Length: 2\r\n\r\nab",
      head ++ "Transfer-Encoding: gzip\r\n\r\n", chunked ++ "zz\r\n", chunked ++ "\r\n",
      chunked ++ "2\r\nhiXX0\r\n\r\n", chunked ++ "2\r\nhi\r\n", chunked ++ "0\r\n",
      "HTTP/1.1 200 OK\r\nX: " ++ String.ofList (List.replicate 70000 'a') ++ "\r\n\r\n"] do
    check (parse text 1000).isNone s!"accepted: {text.take 80}"

def transportTests : IO Unit := do
  -- Tested without a socket: a refused connection would also make a request fail.
  check (parseUrl "http://127.0.0.1:1/a" == some ("127.0.0.1", 1, "/a")) "url"
  check (parseUrl "https://127.0.0.1:1/a").isNone "https accepted"
  let encodes path headers := (encodeRequest "h" 1 path (some "{}") headers).isSome
  check (encodes "/a" [("x", "y")]) "safe request rejected"
  for (path, headers) in [("/a\r\nX: y", []), ("/a\nX: y", []),
      ("/a", [("x", "y\r\nz: w")]), ("/a", [("x\r\nz", "w")])] do
    check (!encodes path headers) "unsafe request encoded"

def main : IO Unit := do
  wireTests
  transportTests
  let ctx : Context := ⟨"abc", 123, "arn", none, none⟩
  let handler := fun (_ : Context) (r : Input) => pure r.name
  let .response json ← dispatch handler ctx "{\"name\":\"Lean\"}"
    | throw <| IO.userError "decode"
  check (json == toJson "Lean") "encode"
  for invalid in ["{", "{}", "{\"name\":1}"] do
    let .error "InvalidEvent" ← dispatch handler ctx invalid
      | throw <| IO.userError "invalid event accepted"
  let fail := fun (_ : Context) (_ : Input) => (throw (IO.userError "private") : IO String)
  let .error "HandlerError" ← dispatch fail ctx "{\"name\":\"Lean\"}"
    | throw <| IO.userError "handler failure"
  let calls ← IO.mkRef #[]
  let send : Transport := fun url _ _ => do
    calls.modify (·.push url)
    return { status := 202, headers := [], body := "" }
  let some api := RuntimeApi.ofAuthority "localhost:9001" send | throw <| IO.userError "authority"
  let failed ← try
    Lambda.serve (α := Input) (β := String) api (throw (IO.userError "private"))
    pure false
  catch _ => pure true
  check failed "init failure must exit"
  check ((← calls.get) == #[api.base ++ "init/error"]) "initialization error reporting"
  let reports ← IO.mkRef #[]
  let mock : Transport := fun url payload _ => do
    if payload.isNone then
      return { status := 200, headers := [("lambda-runtime-aws-request-id", "job-2"),
        ("lambda-runtime-deadline-ms", "350"), ("lambda-runtime-invoked-function-arn", "arn:test"),
        ("lambda-runtime-trace-id", "trace-2")], body := "{\"name\":\"Lean\"}" }
    reports.modify (·.push (url, payload))
    return { status := 202, headers := [], body := "" }
  let observed ← IO.mkRef (none : Option Context)
  let broken := fun (context : Context) (input : Input) => do
    observed.set (some context)
    fail context input
  Lambda.step { api with send := mock } broken
  let some seen ← observed.get | throw <| IO.userError "handler skipped"
  check (seen.requestId == "job-2" && seen.deadlineMs == 350 &&
    seen.invokedFunctionArn == "arn:test" && seen.traceId == some "trace-2") "metadata"
  check ((← reports.get) == #[(api.base ++ "invocation/job-2/error",
    some (errorJson "HandlerError").compress)]) "handler failure report"
  check (!(safeId "../x") && !(safeId "")) "unsafe id"
  check (echoableId "3f1c-9a" && !(echoableId "") && !(echoableId "a b") &&
    !(echoableId "a\r\nX: y") && !(echoableId "é") &&
    !(echoableId (String.ofList (List.replicate 257 'a')))) "invocation id"
  check ((RuntimeApi.ofAuthority "x/a:80" send).isNone) "unsafe authority"
  check (← updateTrace "trace-one") "trace set"
  check ((← IO.getEnv "_X_AMZN_TRACE_ID") == some "trace-one") "trace propagation"
  check (← updateTrace "") "trace clear"
  check ((← IO.getEnv "_X_AMZN_TRACE_ID").isNone) "stale trace"
  -- Compact JSON adds two quote bytes. One `api` serves every case, as one warm worker would.
  let posts ← IO.mkRef (#[] : Array (String × Option String))
  let sink : Transport := fun url payload _ => do
    if payload.isNone then
      return { status := 200, headers := [("lambda-runtime-aws-request-id", "big"),
        ("lambda-runtime-deadline-ms", "1"),
        ("lambda-runtime-invoked-function-arn", "arn:test")], body := "{\"name\":\"Lean\"}" }
    posts.modify (·.push (url, payload))
    return { status := 202, headers := [], body := "" }
  let sized := { api with send := sink }
  let tooLarge := (sized.base ++ "invocation/big/error", some (errorJson "ResponseTooLarge").compress)
  let cases : List (String × Char × Nat × Bool) :=
    [("exact", 'a', maxResponseBytes - 2, true), ("over", 'a', maxResponseBytes - 1, false),
     ("multibyte", 'é', maxResponseBytes / 2, false), ("after", 'a', 1, true)]
  for (label, char, count, accepted) in cases do
    let output := String.ofList (List.replicate count char)
    posts.set #[]
    Lambda.step sized (fun (_ : Context) (_ : Input) => pure output)
    let #[post] := (← posts.get) | throw <| IO.userError s!"{label}: one POST"
    if accepted then check (post.1 == sized.base ++ "invocation/big/response") label
    else check (post == tooLarge) label
  -- A failed trace update takes precedence over the size limit.
  let kinds ← IO.mkRef (#[] : Array String)
  let large : Reply := { status := 200, headers := [("lambda-runtime-aws-request-id", "t"),
    ("lambda-runtime-deadline-ms", "1"), ("lambda-runtime-invoked-function-arn", "arn:test")], body := "", bodyTooLarge := true }
  for (traceOk, expected) in [(false, "TraceSetupError"), (true, "EventTooLarge")] do
    kinds.set #[]
    stepWith (m := IO)
      { next := pure large
        trace := fun _ => pure traceOk
        invoke := fun _ _ => throw <| IO.userError "handler must not run"
        post := fun r => kinds.modify (·.push r.body.compress) }
    check ((← kinds.get) == #[(errorJson expected).compress]) expected
  IO.println "Unit tests passed"
