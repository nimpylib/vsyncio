
from ../private/conditions import Node, Deno, Pure
import ../[stdios, bufferedio, rawio]
include ./comm

when not Pure and not Node:
  import pkg/jsbuiltins/denoDetect
  template DenoNoFdHint = discard
  # Deno does not allow opening arbitrary file descriptors.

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
  when Deno:
    DenoNoFdHint
    return false
  elif Pure:
    # no (real) file handles exist on pure-JS targets
    return false
  else:
    when not Node:
      if inDeno:
        DenoNoFdHint
        return false
    let name = "<fd " & $fd & ">"
    let raw = newNodenoFileIO(filehandle, name, mode)
    if buffering == 0:
      f = raw
    else:
      f = new[BufferedIOBase](raw)
      f.initBufAsPyInternal buffering
    return true

