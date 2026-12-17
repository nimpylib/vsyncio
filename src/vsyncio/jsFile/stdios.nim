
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
else:
  import ./rawio/native

when Pure and Js:
  proc newFakeBackend(): JsObject {.
      importjs: "({getItem: () => prompt(), setItem: () => {}, removeItem: () => {}})".}
    # backend for the (fake) stdio files on pure-JS targets:

template toSpecialName(name): string = '<' & astToStr(name) & '>'

when Js:
  proc new[F: BufferedIOBase](name: string, filehandle: int|FileHandle, mode: FileMode;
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
  template init(name, fd, mode): untyped =
    iobase.name = new[StdioFile](toSpecialName(name), fd, mode)
else:
  template init(name, fd, mode): untyped =
    iobase.name = newNativeFileIO(syncio.name, toSpecialName(name), mode)

init stdin, 0, fmRead
init stdout,1, fmWrite
init stderr,2, fmWrite

export stdin, stdout, stderr

