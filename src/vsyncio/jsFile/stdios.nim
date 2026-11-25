
import pkg/jsbuiltins/dispatch
import ./private/conditions
import ./iobase
import ./stdio
import ./bufferedio
when useVIO:
  from ./rawio import newVirtFileIO
else:
  from ./rawio import newNodenoFileIO
type FileHandle = stdio.FileHandle  # shadow system's syncio.FileHandle
type File = iobase.File  # shadow system's syncio.File

when useVIO:
  proc newFakeBackend(): JsObject {.
      importjs: "({getItem: () => prompt(), setItem: () => {}, removeItem: () => {}})".}
    # backend for the (fake) stdio files on pure-JS targets:

proc new*[F: BufferedIOBase](name: string, filehandle: int|FileHandle, mode: FileMode;
    ): F =
  let fd = FileHandle filehandle
  new[F](
    when useVIO:
      # no process on pure-JS targets: `StdioFile.write` goes through
      # `console` (see ./stdio), reads see EOF, and the fake fd keeps
      # `StdioFile`'s handle dispatch working
      newVirtFileIO(newDiscardBackend(), name, mode, fd = fd)
    else:
      newNodenoFileIO(fd, name, mode)
  )

stdin  = new[StdioFile]("<stdin>",  0, fmRead)
stdout = new[StdioFile]("<stdout>", 1, fmWrite)
stderr = new[StdioFile]("<stderr>", 2, fmWrite)
export stdin, stdout, stderr

