## Raw (unbuffered) binary IO, mirroring Python's `io.RawIOBase` and `io.FileIO`.
##
## `FileIO` is the concrete raw file. A `seekable` file does positioned
## reads/writes (so the buffered layer can track the position itself); the
## standard streams are non-seekable and are read/written sequentially.

import std/jsffi

import pkg/handy_sugars/assumes
import pkg/jscompat/utils/[jstypedarrays, jsarraybuffer, ]
import pkg/pyosstat/stat
import pkg/pyosstat/jsStat
import pkg/pyerrors/[simperr, oserr]

import ../private/[jsutils, consts, blksize]
import ../extra/isatty
import ./private/[helpers, macros, conditions]
import ./rawio/[base, fileio]
export base
export fileio except shallowFileHandle, filePos, posIsSet
import ./iobase

shallowFileHandle

nodenoOrPure:
  type NodeFileIO = ref object of FileIO
do:
  type DenoFileIO = ref object of FileIO
    denoFile: JsObject
do:
  discard
using f: FileIO
method getFileHandle*(f): FileHandle {.raises: [].} = f.fd
method getBlkSize*(f): Blksize {.raises: [OSError].} =
  result = DEFAULT_BUFFER_SIZE
  when StatHasBlksize:
    try:
      result = statAttr(f.fd.int, st_blksize)
    except AttributeError: discard

denoOnly:
 method getBlkSize*(f: DenoFileIO): auto {.raises: [OSError].} =
  var st: Stat
  catchJsErrAndRaise: st = f.denoFile.statSync().to Stat
  try:
    result = st.st_blksize
  except AttributeError:
    return DEFAULT_BUFFER_SIZE

method isatty*(f): bool = isatty(f.fd.cint)

denoOnly:
 method isatty*(f: DenoFileIO): bool =
  f.denoFile.isTerminal().to bool

method initBufAsPy*(f: RawIOBase; buf: int) =
  raise newException(ValueError, "cannot setbuf for raw IO")
method pushCharBack*(f: RawIOBase; c: char) =
  raise newException(IOError, "cannot ungetc for raw IO on JS backend")

nodenoOrPure:
  proc newFileIO*(fd: FileHandle, name: string, mode: FileMode,
      ): FileIO =
    ## For NodeJs backend. As Deno doesn't has file handle API since v2
    let append = mode == fmAppend
    result = NodeFileIO(fd: fd, name: name,
      writable: mode != fmRead)
    if append:
      result.filePos = result.getFileSize()
do:
  proc newDenoFileIO*(denoFile: JsObject,
      name: string, mode: FileMode,
      fd = FileHandle(-1)): FileIO =
    let append = mode == fmAppend
    result = DenoFileIO(fd: fd, denoFile: denoFile,
      name: name,
      writable: mode != fmRead)
    if append:
      result.filePos = result.getFileSize()
do:
  discard

method setFilePos*(f; pos: int64,
    rel: FileSeekPos = fspSet) {.raises: [IOError].} =
  f.posIsSet = true
  case rel
  of fspSet:
    f.filePos = pos
  of fspCur:
    f.filePos += pos
  of fspEnd:
    f.filePos = f.getFileSize() + pos

method getFilePos*(f): int64 {.raises: [].} = f.filePos

denoOnly:
 method setFilePos*(f: DenoFileIO; pos: int64,
    rel: FileSeekPos = fspSet) =
  procCall setFilePos(FileIO(f), pos, rel)
  jsTryAsIOError:
    discard denoSeekSync(f.denoFile, pos, rel.ord.cint)

method endOfFileMayErr*(f): bool =
  f.getFilePos() == f.getFileSize()

#[
TSV Table: Reasons why `A single read() or write() may return shorter number than required`

Cause	Typical FD type	What happens	Return value
End of file reached	Regular file	Fewer bytes remain than requested	> 0 short count; 0 means EOF
Signal interruption	Any	Signal delivered mid-transfer	-1 + EINTR (no bytes yet), or short count if some bytes moved opengroup.org
Internal buffer limit	Pipe / FIFO / tty	Only what fits in the pipe buffer (typically 64 KB on Linux) or one line of terminal input is available github.com	Short count
Data not yet available	Socket, pipe	Only the bytes currently in the kernel buffer are returned ibm.com	Short count
Non-blocking, would block	Any with O_NONBLOCK	No data ready to move	-1 + EAGAIN/EWOULDBLOCK die.net
Kernel size cap	Any (Linux)	write() transfers at most 0x7ffff000 ≈ 2 GB per call man7.org	Short count
Direct I/O partial failure	Regular file (O_DIRECT)	Error may occur mid-transfer	Short count; file offset considered inconsistent man7.org
]#

template ioDoRes(body) =
  jsTryAsIOError:
    result = int body
  f.filePos.inc result

{.hint[XCannotRaiseY]: off.}
template genReadWriteTypedArrayX(T: typedesc; read; pra; body) {.dirty.} =
  method read*(f: T; buf: TypedArray[uint8, auto]; offset, len: int
               ): int {.pra, raises: [IOError], expBufInArr.} = body
RawIOBase.genReadWriteTypedArrayX read, base, unreachable
genReadWriteTypedArray read, buf: f.read(buf, 0, buf.len)

RawIOBase.genReadWriteTypedArrayX write, base, unreachable
genReadWriteTypedArray write, buf: f.write(buf, 0, buf.len)

{.pragma: noOp.}
template genReadWriteTypedArrayX(T: typedesc; read, body) {.dirty.} =
  genReadWriteTypedArrayX T, read, noOp, body

nodenoOrPure:
 proc posParam(f: NodeFileIO; bigInt: static[bool] = true): JsObject =
  # NOTE: node's `fs` requires a JS `number` here.
  #   As writeSync doesn't accept BigInt (while readSync does)
  if f.posIsSet:
    when bigInt: f.filePos.toJs
    else: cint(f.filePos).toJs
  else: jsNull
do: discard
do: discard

nodenoOrPure:
 NodeFileIO.genReadWriteTypedArrayX read:
  ioDoRes fsReadSync(f.fd.cint, buf, offset, len, f.posParam)
do:
 DenoFileIO.genReadWriteTypedArrayX read:
  ioDoRes denoReadSync(f.denoFile, buf.subarray(offset, offset+len))
do: discard

nodenoOrPure:
 NodeFileIO.genReadWriteTypedArrayX write:
  ioDoRes fsWriteSync(f.fd.cint, buf, offset, len, f.posParam(false))
do:
 DenoFileIO.genReadWriteTypedArrayX write:
  ioDoRes denoWriteSync(f.denoFile, buf.subarray(offset, offset+len))
do: discard


nodenoOrPure:
 method getFileSize*(f: NodeFileIO): int64 =
  jsTryAsIOError:
    result = int64(jsFstatSize(fsFstatSync(f.fd.cint)))
do:
 method getFileSize*(f: DenoFileIO): int64 =
  jsTryAsIOError:
    result = int64(denoSeekSync(f.denoFile, 0, 2))
    discard denoSeekSync(f.denoFile, f.filePos, fspSet.ord.cint)
do: discard

# NOTE: these are `flush` (not `flushFile`) overrides, matching
#   `IOBase.flush`'s `raises: [IOError]` contract; the base
#   `IOBase.flushFile` calls `flush` and swallows its errors
method flush*(f) =
  if f.closed:
    raise newException(IOError, ioOnClosedErrMsg)

nodenoOrPure:
 method close*(f: NodeFileIO) {.raises: [].} =
  # we shall not set f.fd to -1 as we need
  #   node to raise error with EBADF errno when acting on closed file
  # otherwise, a
  #   `RangeError: The value of "fd" is out of range. It must be >= 0 && <= 2147483647. Received -1`
  #   will be thrown
  if not f.closed:
    fsCloseSync(f.fd.cint)
  procCall(RawIOBase(f).close())
do:
 method close*(f: DenoFileIO) {.raises: [].} =
  # we shall not set f.denoFile to jsUndefined as we need
  #   with the same reason above.
  if not f.closed:
    denoClose(f.denoFile)
  procCall(RawIOBase(f).close())
do: discard

# NOTE: imported (and exported) at the END so that `VirtFileIO`'s methods
#   can attach to `FileIO`'s, which are defined above;
#   otherwise Nim errors: invalid declaration order
import ./rawio/virt
export virt

