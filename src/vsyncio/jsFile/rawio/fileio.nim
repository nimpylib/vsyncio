
import std/jsffi
import pkg/pyosstat/stat
import pkg/pyerrors/simperr
import ../../private/[jsutils, consts, blksize]
import ../../extra/[isatty, truncate]
import ./base
export base, DEFAULT_BUFFER_SIZE

type FileHandleT = iobase.FileHandle
template shallowFileHandle* {.dirty.} =
  bind FileHandleT
  type FileHandle = FileHandleT  # shadow system's syncio.FileHandle
shallowFileHandle

type
  FileIO* = ref object of RawIOBase
    name*: string
    fd*: FileHandle
    filePos: int64  ## used for getFilePos and after setFilePos
    # XXX: tho Deno.File has seek[Sync], it lacks tell (
    #   NOTE: `seek(0, 1)` will error on unseekable so cannot be used)
    posIsSet: bool

using self: FileIO
proc filePos*(self): var int64 = self.filePos
proc posIsSet*(self): var bool = self.posIsSet

using f: FileIO
method getFileHandle*(f): FileHandle {.raises: [].} = f.fd
method getBlkSize*(f): Blksize {.raises: [OSError].} =
  result = DEFAULT_BUFFER_SIZE
  when StatHasBlksize:
    try:
      result = statAttr(f.fd.int, st_blksize)
    except AttributeError: discard

method isatty*(f): bool = isatty(f.fd.cint)

method truncate*(f; size = f.getFilePos()): int64 =
  ftruncate(f.fd.cint, size.cint)
  size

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
method endOfFileMayErr*(f): bool =
  f.getFilePos() == f.getFileSize()

# NOTE: these are `flush` (not `flushFile`) overrides, matching
#   `IOBase.flush`'s `raises: [IOError]` contract; the base
#   `IOBase.flushFile` calls `flush` and swallows its errors
method flush*(f) =
  if f.closed:
    raise newException(IOError, ioOnClosedErrMsg)

