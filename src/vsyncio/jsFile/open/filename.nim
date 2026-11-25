
import std/jsffi
import pkg/jscompat/utils/dispatch
import pkg/pyerrors/oserr
import pkg/errno/errnoUtils
from ../private/conditions import Node, Deno, Pure, useVIO
when not useVIO and not Node:
  import pkg/jsbuiltins/denoDetect
import ../../private/jsutils
import ../[rawio, bufferedio]
import ../private/helpers
include ./comm

# NOTE: `catchJsErrAndRaise` and `catchJsErrAndSetErrno` used below
# come from `pkg/pyerrors/oserr` (imported by pyio_open.nim)

proc open*(f: var File, p: string, mode: FileMode = fmRead, buffering = -1): bool =
  var raw: RawIOBase
  when useVIO:
    # no real filesystem: open on the configured storage backend
    #   (ref ./rawio/virt for how to configure it)
    let backend = getVSyncioBackend()
    if backend.isNil: return false
    try:
      raw = newVirtFileIO(backend, p, mode)
    except IOError:
      return false
  else:
    when not Node:
      if inDeno:
        var denoFile: JsObject = jsNull
        catchJsErrAndSetErrno:
          denoFile = denoOpenSync(cstring p, denoOpenOpts(mode))
        if denoFile.isNull: return false
        raw = newDenoFileIO(denoFile, p, mode)
    when not Deno:
      const jsPrivOpenFlags: array[FileMode, cstring] = [
        cstring"r", "w", "w+", "r+", "a"
      ]
      if raw.isNil:
        var fd: cint = -1
        catchJsErrAndSetErrno block:
          fd = fsOpenSync(cstring p, jsPrivOpenFlags[mode])
        if fd < 0: return false
        raw = newNodenoFileIO(FileHandle fd, p, mode)
  if buffering == 0:
    f = raw
  else:
    f = new[BufferedIOBase](raw)
    f.initBufAsPyInternal buffering
  result = true

proc open*(filename: string,
            mode: FileMode = fmRead, buffering = -1): File =
  if not open(result, filename, mode, buffering):
    raise newException(IOError, "cannot open: " & filename)
