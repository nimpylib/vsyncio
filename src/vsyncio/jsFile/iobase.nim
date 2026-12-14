
## Root of the file IO hierarchy, mirroring Python's `io.IOBase`.
import std/strformat
import std/macros
import pkg/handy_sugars/assumes
import pkg/jscompat/npointer
export npointer
import ../private/blksize
import ../private/warnings/warncls
from std/syncio import FileHandle
export FileHandle

type
  IOBase* = ref object of RootObj
    closed: bool
type
  File* = IOBase

var stdin*, stdout*, stderr*: File  ## NOTE: init in ./stdios

using f: IOBase
proc closed*(f): bool = f.closed
template notImpl = unreachable
proc notImplBaseImpl(exceptions, def: NimNode): NimNode =
  def.addPragma ident"base"
  def.addPragma nnkExprColonExpr.newTree(
    ident"raises",
    exceptions
  )
  def.body = bindSym"notImpl"
  result = def
macro notImplBase(exceptions; def) =
  notImplBaseImpl exceptions, def
macro ionotImplBase(def) =
  notImplBaseImpl parseExpr"[IOError]", def
{.pragma: bIO, base, raises: [IOError].}

method getFilePos*(f): int64 {.ionotImplBase.}
method setFilePos*(f; pos: int64,
    rel: FileSeekPos = fspSet) {.ionotImplBase.}
method getFileSize*(f): int64 {.ionotImplBase.}

{.hint[XCannotRaiseY]: off.}
method initBufAsPy*(f; buf: int) {.base, raises: [IOError, ValueError, Warning].} =
  ## EXT.
  unreachable
method pushCharBack*(f; c: char) {.ionotImplBase.} ## \
## EXT. for impl for peekChar
method isatty*(f): bool {.
  notImplBase: [].}  ## EXT. like isatty in std/terminal
method truncate*(f; size = f.getFilePos()): int64 {.discardable,
  notImplBase: [IOError, OSError].}  ## EXT.

method getBlkSize*(f): Blksize {.notImplBase: [OSError].}  ## EXT. like CPython's `f(.raw)._blksize`
method getFileHandle*(f): FileHandle {.notImplBase: [].}

method close*(f) {.base, raises: [].} =
  if f.closed: return
  f.closed = true

method flush*(f) {.ionotImplBase.}  ## EXT. \
  ## however, flushFile has default implementation using this,
  ##   while this method must be implemented.
method flushFile*(f) {.base, raises: [].} =
  try: f.flush()
  except IOError: discard

const PtrCompat = NPointer is pointer

method readBuffer*(f; buffer: NPointer; len: Natural): int {.ionotImplBase.}

template implReads(pExpr){.dirty.} =
  let len = dst.len
  when PtrCompat:
    let p = dst[0].addr
  else:
    let p = alloc(len)
    defer: dealloc p
  result = f.readBuffer(p, len)
  when not PtrCompat:
    if result > 0:
      for i in 0..<result:
        dst[i] = pExpr

method readChars*(f; dst: var openArray[char]): int {.bIO.} = implReads cast[char](p.getUint8(i))
method readBytes*(f; dst: var openArray[ int8]): int {.bIO.} = implReads p.getInt8 i
method readBytes*(f; dst: var openArray[uint8]): int {.bIO.} = implReads p.getUint8 i

method readChar*(f): char {.bIO.} =
  let p = alloc(1)
  defer: dealloc p
  let n = f.readBuffer(p, 1)
  if n == 0:
    raise new EOFError
  result = cast[char](p.getUint8(0))

method endOfFileMayErr*(f): bool {.bIO.} =
  ## EXT.
  try:
    let c = f.readChar()
    f.pushCharBack(c)
  except EOFError:
    return true
method endOfFile*(f): bool {.base, raises: [].} =
  try:
    result = f.endOfFileMayErr
  except IOError:
    #XXX: Nim's std/syncio ignore endOfFile's IOError
    return true

method readAll*(f): string {.bIO.} =
  const BUF = 8 * 1024
  var buf = alloc(BUF)
  defer: dealloc buf
  while true:
    let n = f.readBuffer(buf, BUF)
    if n <= 0: break
    result.add buf, n

method readLine*(f): string {.bIO.} =
  try:
    while true:
      let c = f.readChar()
      if c == '\n':
        if result.len > 0 and result[^1] == '\r':
          result.setLen(result.len - 1)
        return
      result.add c
  except EOFError as e:
    if result.len == 0:
      raise e
    return

method writeBuffer*(f; buffer: NPointer, len: Natural): int {.ionotImplBase.}
proc writeBufferChk(f; buffer: NPointer, len: Natural) =
  let n = f.writeBuffer(buffer, len)
  if n < len:
    let nLen = len-n
    let nn = f.writeBuffer(buffer.withOffset(n), nLen)
    if nn != nLen:
      raise newException(IOError,
        fmt"expect to write {len} bytes but" & (
          if (n>=0 and nn>=0): fmt"only {n+nn} is written"
          else: fmt"two trials returned {n} and {nn}"
        )
      )


method write*(f; c: char) {.bIO.} =
  let p = alloc(1)
  defer: dealloc p
  p.setUint8 0, cast[uint8](c)
  f.writeBufferChk(p, 1)

method write*(f; s: string) {.bIO.} =
  let (p, L) = s.getROPtr
  f.writeBufferChk(p, L)

method write*(f; s: cstring) {.bIO.} =
  ## uses utf-8 encoding by default
  let (p, L) = s.getROPtr
  f.writeBufferChk(p, L)

method writeLine*(f; s: string)  {.bIO.} =
  f.write(s)
  f.write("\p")

