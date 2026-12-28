/-! Reading one HTTP/1.x response from the Runtime API, independent of the socket. -/

namespace AwsLambda.Wire

structure Response where
  status : Nat
  /-- Names are lower case and values are trimmed. -/
  headers : List (String × String)
  body : ByteArray := .empty
  bodyTooLarge : Bool := false
  /-- The connection sits at the end of this response and may carry another request. -/
  reusable : Bool := false

/-- Bound on the status line and headers, and on each chunk-size or trailer line. -/
def maxHeadBytes : Nat := 64 * 1024

variable {m : Type → Type} [Monad m] [MonadExceptOf IO.Error m]

private def malformed (what : String) : m α :=
  throw <| IO.userError s!"Malformed Runtime API response: {what}"

/-- Bytes received but not yet consumed start at `pos`. -/
private structure Buffer where
  data : ByteArray := .empty
  pos : Nat := 0

private def Buffer.size (b : Buffer) : Nat := b.data.size - b.pos

/-- Append the next piece of the stream, or return `none` at its end. -/
private def fill (recv : m (Option ByteArray)) (b : Buffer) : m (Option Buffer) := do
  let some chunk ← recv | return none
  -- Nothing is pending during most of a large body, so the chunk is used as it is.
  if b.size == 0 then return some ⟨chunk, 0⟩
  let kept := if b.pos == 0 then b.data else b.data.extract b.pos b.data.size
  return some ⟨kept ++ chunk, 0⟩

private def findCrlf (data : ByteArray) (start : Nat) : Option Nat := Id.run do
  for i in [start:data.size] do
    if data[i]! == 13 && i + 1 < data.size && data[i + 1]! == 10 then return some i
  return none

/-- Consume one CRLF-terminated line. -/
private def readLine (recv : m (Option ByteArray)) (b : Buffer) : m (String × Buffer) := do
  let mut b := b
  let mut scanned := 0
  repeat
    if let some stop := findCrlf b.data (b.pos + scanned) then
      let some line := String.fromUTF8? (b.data.extract b.pos stop) | malformed "text"
      return (line, { b with pos := stop + 2 })
    if b.size > maxHeadBytes then malformed "line too long"
    -- A CR may be the last byte so far.
    scanned := b.size - 1
    let some more ← fill recv b | malformed "truncated"
    b := more
  malformed "truncated"

/-- Consume exactly `count` bytes into `body`. -/
private def readExact (recv : m (Option ByteArray)) (b : Buffer) (count : Nat) (body : ByteArray) :
    m (ByteArray × Buffer) := do
  let mut b := b
  let mut left := count
  let mut body := body
  repeat
    let taken := min left b.size
    body := b.data.copySlice b.pos body body.size taken false
    b := { b with pos := b.pos + taken }
    left := left - taken
    if left == 0 then break
    let some more ← fill recv b | malformed "truncated"
    b := more
  return (body, b)

private def decimal? (text : String) : Option Nat :=
  if !text.isEmpty && text.toList.all Char.isDigit then text.toNat? else none

/-- A chunk size in hexadecimal, ignoring any chunk extension. -/
private def chunkSize? (line : String) : Option Nat := do
  let digits := (line.takeWhile (· != ';')).trimAscii.toString.toList
  guard (!digits.isEmpty && digits.length ≤ 8)
  digits.foldlM (init := 0) fun n c => do
    if c.isDigit then return n * 16 + (c.toNat - '0'.toNat)
    let l := c.toLower
    guard ('a' ≤ l && l ≤ 'f')
    return n * 16 + (l.toNat - 'a'.toNat + 10)

/-- The chunked body, or `none` once it exceeds `limit`. -/
private def readChunked (recv : m (Option ByteArray)) (limit : Nat) (b : Buffer) :
    m (Option (ByteArray × Buffer)) := do
  let mut b := b
  let mut body := ByteArray.empty
  repeat
    let (line, afterSize) ← readLine recv b
    let some size := chunkSize? line | malformed "chunk size"
    b := afterSize
    if size == 0 then break
    if body.size + size > limit then return none
    -- The Runtime API sends a large event as one chunk. Its size is already within `limit`.
    if body.isEmpty then body := .emptyWithCapacity size
    let (grown, afterData) ← readExact recv b size body
    body := grown
    let (empty, afterEnd) ← readLine recv afterData
    unless empty.isEmpty do malformed "chunk end"
    b := afterEnd
  -- Trailers end with an empty line.
  let mut trailerBytes := 0
  repeat
    let (line, after) ← readLine recv b
    b := after
    if line.isEmpty then break
    trailerBytes := trailerBytes + line.utf8ByteSize
    if trailerBytes > maxHeadBytes then malformed "trailers too long"
  return some (body, b)

/-- The body of a response without framing, or `none` once it exceeds `limit`. -/
private def readToEnd (recv : m (Option ByteArray)) (limit : Nat) (b : Buffer) :
    m (Option ByteArray) := do
  let mut body := b.data.extract b.pos b.data.size
  repeat
    if body.size > limit then return none
    let some chunk ← recv | break
    body := body ++ chunk
  return some body

/-- Read a response whose body is at most `limit` bytes. A larger body is left unread and
reported with `bodyTooLarge`, keeping the status and headers. -/
def readResponse (recv : m (Option ByteArray)) (limit : Nat) : m Response := do
  let (statusLine, afterStatus) ← readLine recv {}
  let version :: code :: _ := statusLine.splitOn " " | malformed "status line"
  unless version == "HTTP/1.1" || version == "HTTP/1.0" do malformed "version"
  let some status := decimal? code | malformed "status"
  let mut b := afterStatus
  let mut fields : Array (String × String) := #[]
  let mut headBytes := statusLine.utf8ByteSize
  repeat
    let (line, after) ← readLine recv b
    b := after
    if line.isEmpty then break
    headBytes := headBytes + line.utf8ByteSize
    if headBytes > maxHeadBytes then malformed "headers too long"
    if let key :: rest@(_ :: _) := line.splitOn ":" then
      fields := fields.push (key.toLower, (String.intercalate ":" rest).trimAscii.toString)
  let headers := fields.toList
  let values name := headers.filterMap fun (key, value) => if key == name then some value else none
  let persistent := version == "HTTP/1.1" &&
    !(values "connection").any (·.toLower == "close")
  let tooLarge : Response := { status, headers, bodyTooLarge := true }
  let complete (body : ByteArray) (rest : Buffer) : Response :=
    { status, headers, body, reusable := persistent && rest.size == 0 }
  match values "transfer-encoding", values "content-length" with
  | [], [] =>
    let some body ← readToEnd recv limit b | return tooLarge
    return { status, headers, body }
  | [], first :: others =>
    let some length := decimal? first | malformed "content length"
    unless others.all (· == first) do malformed "content length"
    if length > limit then return tooLarge
    let (body, rest) ← readExact recv b length (.emptyWithCapacity length)
    return complete body rest
  | [coding], _ =>
    unless coding.toLower == "chunked" do malformed "transfer encoding"
    let some (body, rest) ← readChunked recv limit b | return tooLarge
    return complete body rest
  | _, _ => malformed "transfer encoding"

end AwsLambda.Wire
