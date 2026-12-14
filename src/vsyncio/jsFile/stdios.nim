
const Js = defined(js)
when Js:
  import pkg/jsbuiltins/dispatch
  import ./stdio
import ../private/conditions
import ./iobase
import ./bufferedio
when Pure:
  from ./rawio import newVirtFileIO
elif Js:
  from ./rawio import newNodenoFileIO

when Pure and Js:
  proc newFakeBackend(): JsObject {.
      importjs: "({getItem: () => prompt(), setItem: () => {}, removeItem: () => {}})".}
    # backend for the (fake) stdio files on pure-JS targets:

when Js:
  proc new*[F: BufferedIOBase](name: string, filehandle: int|FileHandle, mode: FileMode;
      ): F =
    let fd = FileHandle filehandle
    new[F](
      when Pure:
        # no process on pure-JS targets: `StdioFile.write` goes through
        # `console` (see ./stdio), reads see EOF, and the fake fd keeps
        # `StdioFile`'s handle dispatch working
        newVirtFileIO(newFakeBackend(), name, mode, fd = fd)
      else:
        newNodenoFileIO(fd, name, mode)
    )

  stdin  = new[StdioFile]("<stdin>",  0, fmRead)
  stdout = new[StdioFile]("<stdout>", 1, fmWrite)
  stderr = new[StdioFile]("<stderr>", 2, fmWrite)
export stdin, stdout, stderr

