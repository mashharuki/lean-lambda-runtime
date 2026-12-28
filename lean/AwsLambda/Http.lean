import Std.Async.DNS
import Std.Async.TCP
import Std.Async.Timer
import AwsLambda.Wire

namespace AwsLambda
open Std Async Std.Net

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

private def failed : IO.Error := IO.userError "Runtime API transport failed"

/-- Split `http://host:port/path`. -/
private def parseUrl (url : String) : Option (String × UInt16 × String) := do
  let "" :: rest := url.splitOn "http://" | none
  let authority :: segments@(_ :: _) := (String.intercalate "http://" rest).splitOn "/" | none
  let [host, port] := authority.splitOn ":" | none
  let port ← port.toNat?
  guard (port < 65536)
  return (host, port.toUInt16, "/" ++ String.intercalate "/" segments)

/-- The bytes of a request. Line breaks in the path or a header would inject headers. -/
private def encodeRequest (host : String) (port : UInt16) (path : String) (payload : Option String)
    (headers : List (String × String)) : Option (Array ByteArray) := do
  let clean (s : String) := s.toList.all fun c => c != '\r' && c != '\n'
  guard (clean path && headers.all fun (name, value) => clean name && clean value)
  let method := if payload.isSome then "POST" else "GET"
  let mut head := s!"{method} {path} HTTP/1.1\r\nHost: {host}:{port}\r\n"
  for (name, value) in headers do
    head := head ++ name ++ ": " ++ value ++ "\r\n"
  let body := (payload.getD "").toUTF8
  if payload.isSome then
    head := head ++ s!"Content-Type: application/json\r\nContent-Length: {body.size}\r\n"
  return #[(head ++ "\r\n").toUTF8, body]

private def connect (host : String) (port : UInt16) : Async TCP.Socket.Client := do
  let addresses ← DNS.getAddrInfo host (toString port) (some .ipv4)
  let some (IPAddr.v4 address) := addresses[0]? | throw failed
  let client ← TCP.Socket.Client.mk
  client.connect (.v4 ⟨address, port⟩)
  client.noDelay
  return client

/-- Lambda may freeze a waiting worker, so only terminal POSTs have a time limit. -/
private def withLimit (limit : Option Time.Millisecond.Offset) (action : Async α) : Async α := do
  let some duration := limit | action
  let timer ← Sleep.mk duration
  try
    let result ← Async.race (some <$> action) (do timer.wait; return none) (prio := .default)
    let some value := result | throw failed
    return value
  finally
    timer.stop

/-- The most one read returns. Every read is a round trip through the event loop, which is slow
with the small CPU share of a low-memory function. See `docs/investigations`. -/
private def receiveBytes : UInt64 := 1024 * 1024

/-- A Runtime API client over one TCP connection at a time.

Each POST opens a new connection, so a connection that idled while the handler ran is never used
and nothing has to be sent twice. The following poll reuses it. -/
def socketTransport : IO Transport := do
  let kept ← IO.mkRef (none : Option TCP.Socket.Client)
  return fun url payload requestHeaders => do
    let some (host, port, path) := parseUrl url | throw failed
    let some request := encodeRequest host port path payload requestHeaders | throw failed
    let idle ← kept.modifyGet fun client => (client, none)
    let reused ← match idle, payload with
      | some client, none => pure (some client)
      | some client, some _ => client.close; pure none
      | none, _ => pure none
    let current ← IO.mkRef reused
    let exchange : Async Wire.Response := do
      let client ← match reused with
        | some client => pure client
        | none =>
          let client ← connect host port
          current.set (some client)
          pure client
      client.sendAll request
      Wire.readResponse (client.recv? receiveBytes) maxEventBytes
    let response ← try
      (withLimit (payload.map fun _ => 15000) exchange).block
    catch _ =>
      if let some client ← current.get then client.close
      throw failed
    if let some client ← current.get then
      if response.reusable then kept.set (some client) else client.close
    if response.bodyTooLarge && payload.isSome then
      throw <| IO.userError "Oversized acknowledgement"
    let body ← match payload with
      | some _ => pure ""
      | none =>
        let some text := String.fromUTF8? response.body | throw failed
        pure text
    return { response with body }

end AwsLambda
