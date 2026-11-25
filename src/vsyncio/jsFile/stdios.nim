

import pkg/handy_sugars/assumes
import pkg/jsbuiltins/dispatch
from ./private/helpers import jsExpr
from ./private/conditions import Node, Deno, Pure, useVIO
import ./iobase
import ./stdio
import ./bufferedio
when not Deno:
  import pkg/jsbuiltins/denoDetect
when Pure:
  from ./rawio import newVirtFileIO
else:
  when not Deno:
    from ./rawio import newFileIO
  when not Node:
    from ./rawio import newDenoFileIO

type FileHandle = stdio.FileHandle  # shadow system's syncio.FileHandle
type File = iobase.File  # shadow system's syncio.File

when useVIO:
  proc newFakeBackend(): JsObject {.
      importjs: "({getItem: () => prompt(), setItem: () => {}, removeItem: () => {}})".}
    # backend for the (fake) stdio files on pure-JS targets:

when not Pure and not Deno:
  proc new*[F: BufferedIOBase](name: string, filehandle: int|FileHandle, mode: FileMode;
      ): F =
    new[F](newFileIO(FileHandle filehandle, name, mode))

proc newStdFile(name: string, filehandle: int, mode: FileMode): File =
  when useVIO:
    # no process on pure-JS targets: `StdioFile.write` goes through
    # `console` (see ./stdio), reads see EOF, and the fake fd keeps
    # `StdioFile`'s handle dispatch working
    new[StdioFile](newVirtFileIO(newFakeBackend(), name, mode,
      fd = FileHandle filehandle))
  elif Deno:
    let denoFile = case filehandle
      of 0: jsExpr"Deno.stdin"
      of 1: jsExpr"Deno.stdout"
      of 2: jsExpr"Deno.stderr"
      else:
        unreachable
    new[StdioFile](newDenoFileIO(denoFile, name, mode,
      fd = FileHandle filehandle))
  elif Node:
    new[StdioFile](name, filehandle, mode)
  else:  # built without a -d:define: dispatch at runtime
    if inDeno:
      let denoFile = case filehandle
        of 0: jsExpr"Deno.stdin"
        of 1: jsExpr"Deno.stdout"
        of 2: jsExpr"Deno.stderr"
        else:
          unreachable
      new[StdioFile](newDenoFileIO(denoFile, name, mode,
        fd = FileHandle filehandle))
    else:
      new[StdioFile](name, filehandle, mode)

stdin  = newStdFile("<stdin>",  0, fmRead)
stdout = newStdFile("<stdout>", 1, fmWrite)
stderr = newStdFile("<stderr>", 2, fmWrite)
export stdin, stdout, stderr

