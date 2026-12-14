
## Root of the file IO hierarchy, mirroring Python's `io.IOBase`.
import std/strformat
import std/macros
import pkg/handy_sugars/assumes
import pkg/jscompat/npointer
export npointer
import pkg/errno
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
proc writeBufferEnsure(f; buffer: NPointer, len: Natural) =
  ## Write all `len` bytes, mirroring CPython's write-all loop: a short count
  ## (see the cause table in `rawio/nodeno.nim`) is retried for the remaining
  ## bytes, and `EINTR` restarts the same slice.  Like a blocking `write`, a
  ## write that makes no forward progress (`EAGAIN`, or a stray `0`) raises
  ## instead of spinning forever.
  var written = 0
  while written < len:
    setErrno0()  # only inspect the errno of this very attempt
    let n = f.writeBuffer(buffer.withOffset(written), len - written)
    if n > 0:
      inc written, n
      continue
    let err = getErrno()
    if err == EINTR:
      continue  # interrupted before any byte moved; retry the same slice
    if err == EAGAIN or err == EWOULDBLOCK:
      raise newException(IOError,
        fmt"writeBuffer: would block at byte {written}/{len} (EAGAIN)")
    if n == 0:
      raise newException(IOError,
        fmt"writeBuffer: no progress at byte {written}/{len} (errno {err})")
    raise newException(IOError,
      fmt"writeBuffer: write failed at byte {written}/{len} (ret {n}, errno {err})")


method write*(f; c: char) {.bIO.} =
  let p = alloc(1)
  defer: dealloc p
  p.setUint8 0, cast[uint8](c)
  f.writeBufferEnsure(p, 1)

method write*(f; s: string) {.bIO.} =
  let (p, L) = s.getROPtr
  f.writeBufferEnsure(p, L)

method write*(f; s: cstring) {.bIO.} =
  ## uses utf-8 encoding by default
  let (p, L) = s.getROPtr
  f.writeBufferEnsure(p, L)

method writeLine*(f; s: string)  {.bIO.} =
  f.write(s)
  f.write("\p")

