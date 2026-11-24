
import ./base
import ../iobase

template shallowFileHandle* {.dirty.} =
  type FileHandle = iobase.FileHandle  # shadow system's syncio.FileHandle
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

