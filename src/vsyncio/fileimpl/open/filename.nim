
import ../../private/conditions
const Js = defined(js)
when Js:
  from ../private/conditions import Node, Deno, Pure, nodenoExpr
  when not useVIO:
    when not Node:
      import std/jsffi
    import pkg/pyerrors/oserr
    import ../../private/jsutils
    import ../private/helpers
import ../[rawio, bufferedio]
include ./comm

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
  elif Js:
    nodenoExpr:
      const jsPrivOpenFlags: array[FileMode, cstring] = [
        cstring"r", "w", "w+", "r+", "a"
      ]
      if raw.isNil:
        var fd: cint = -1
        catchJsErrAndSetErrno block:
          fd = fsOpenSync(cstring p, jsPrivOpenFlags[mode])
        if fd < 0: return false
        raw = newNodenoFileIO(FileHandle fd, p, mode)

    do:
      var denoFile: JsObject = jsNull
      catchJsErrAndSetErrno block:
        denoFile = denoOpenSync(cstring p, denoOpenOpts(mode))
      if denoFile.isNull: return false
      raw = newDenoFileIO(denoFile, p, mode)
  when useVIO or Js:
    if buffering == 0:
      f = raw
    else:
      f = new[BufferedIOBase](raw)
      f.initBufAsPyInternal buffering
    result = true
  elif defined(nimdoc): raise newException(IOError, "this does thing on nimdoc")
  else: {.error: "unreachable".}

proc open*(filename: string,
            mode: FileMode = fmRead, buffering = -1): File =
  if not open(result, filename, mode, buffering):
    raise newException(IOError, "cannot open: " & filename)
