
const Js = defined(js)
when Js:
  import ../private/conditions
import ../[stdios, bufferedio, rawio]
include ./comm

proc open*(f: var File, filehandle: FileHandle,
    mode: FileMode = fmRead; buffering = -1): bool =
  let fd = filehandle.cint
  if fd < 0: return false
  template retf(tf) =
    f = tf
    return true
  case fd
  of 0: retf stdin
  of 1: retf stdout
  of 2: retf stderr
  else: discard
  when not Js:
    #TODO:fdopen
    discard
  else:
    nodenoExpr:
      let name = "<fd " & $fd & ">"
      let raw = newNodenoFileIO(filehandle, name, mode)
      if buffering == 0:
        f = raw
      else:
        f = new[BufferedIOBase](raw)
        f.initBufAsPyInternal buffering
      return true
    do:
      #TODO:fdopen Deno does not allow opening arbitrary file descriptors.
      # and no (real) file handles exist on pure-JS targets
      return false

