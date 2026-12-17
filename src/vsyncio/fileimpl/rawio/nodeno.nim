
import std/jsffi
import pkg/jscompat/utils/catchJsErr
import pkg/jsbuiltins/[
  jsdataview,
]
import ../private/[helpers, conditions]
denoOnly:
  import pkg/handy_sugars/assumes
  import pkg/pyosstat/[stat, jsStat]
  import pkg/pyerrors/[oserr, simperr]
import ./private/utils
import ./fileio

nodenoOrPure:
  type NodeFileIO = ref object of FileIO
do:
  type DenoFileIO = ref object of FileIO
    denoFile: JsObject
do: discard

denoOnly:
 method getBlkSize*(f: DenoFileIO): auto {.raises: [OSError].} =
  var st: Stat
  catchJsErrAndRaise block:
    st = f.denoFile.statSync().to Stat
  try:
    result = st.st_blksize
  except AttributeError:
    return DEFAULT_BUFFER_SIZE

denoOnly:
 method isatty*(f: DenoFileIO): bool =
  f.denoFile.isTerminal().to bool

denoOnly:
  method truncate*(f: DenoFileIO; size = f.getFilePos()): int64 =
    # Deno.File.truncate[Sync]: no 2nd arg means to truncate the entire file contents
    catchJsErrAndRaise block:
      f.denoFile.truncateSync(size.cint).to void
    size

proc init(result: FileIO; fd: FileHandle, name: string, mode: FileMode,
    ) =
  ## .. warning:: For Deno backend fd must be 0,1,2 (As Deno doesn't has file handle API since v2)
  let append = mode == fmAppend
  result.fd = fd
  result.name = name
  result.writable = mode != fmRead
  if append:
    result.filePos = result.getFileSize()

proc newNodenoFileIO*(fd: FileHandle, name: string, mode: FileMode,
    ): FileIO =
  ## .. warning:: For Deno backend `fd` must be 0,1,2 (As Deno doesn't has file handle API since v2)
  result = nodenoExpr(new NodeFileIO, block:
    let denoFile = case fd.int
      of 0: jsExpr"Deno.stdin"
      of 1: jsExpr"Deno.stdout"
      of 2: jsExpr"Deno.stderr"
      else:
        unreachable
    DenoFileIO(denoFile: denoFile)
  )
  result.init(fd, name, mode)

denoOnly:
  proc newDenoFileIO*(denoFile: JsObject,
      name: string, mode: FileMode,
      fd = FileHandle(-1)): FileIO =
    result = DenoFileIO(denoFile: denoFile)
    result.init(fd, name, mode)

denoOnly:
 method setFilePos*(f: DenoFileIO; pos: int64,
    rel: FileSeekPos = fspSet) =
  procCall setFilePos(FileIO(f), pos, rel)
  jsTryAsIOError:
    discard denoSeekSync(f.denoFile, pos, rel.ord.cint)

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

{.pragma: noOp.}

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

template genBufX(T; readBuffer; doBody) {.dirty.} =
  method readBuffer*(f: T, buffer: NPointer, len: Natural): int =
    buffer.asDataViewIt:
      let buf = newUint8Array(it.buffer, it.byteOffset, len.cint)
      const offset = 0
      ioDoRes doBody
template genBufR(T; doBody) = genBufX T, readBuffer, doBody
template genBufW(T; doBody) = genBufX T, writeBuffer, doBody

nodenoOrPure:
  genBufR NodeFileIO,  fsReadSync(f.fd.cint, buf, offset, len, f.posParam)
  genBufW NodeFileIO, fsWriteSync(f.fd.cint, buf, offset, len, f.posParam(false))
do:
  genBufR DenoFileIO,  denoReadSync(f.denoFile, buf.subarray(offset, offset+len))
  genBufW DenoFileIO, denoWriteSync(f.denoFile, buf.subarray(offset, offset+len))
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

