
import ../private/conditions
const Js = defined(js)

when Js or useVIO:
  var removeFileImpl: proc (path: cstring){.noconv, raises: [OSError].}
  template set_removeFileImpl*(prc: typeof(removeFileImpl)) {.dirty.} =
    bind removeFileImpl
    removeFileImpl = prc
  template genCb {.dirty.} =
    set_removeFileImpl proc (path: cstring){.noconv, raises: [OSError].} =
      removeFileRaw(path)
    proc removeFile(path: string) = removeFileImpl cstring path
when Js:
  import pkg/jscompat/utils/[dispatch, denoAttrs]
  import pkg/pyerrors/oserr
  proc removeFileJs(path: cstring) {.
    importByNodeOrDeno(fsModInJs&".unlinkSync", "Deno.removeSync"),
    noconv, raises: [].}
  proc removeFileRaw*(path: cstring) =
    ## internal. the platform default impl (node `fs.unlinkSync`/Deno `removeSync`),
    ## exported so that `set_removeFileImpl` can restore it
    catchJsErrAndRaise block:
      removeFileJs path
  genCb
else:
  from std/os import nil
  proc removeFileRaw*(path: cstring) =
    os.removeFile $path
  when useVIO:
    genCb
  else:
    proc removeFile(path: string) =
      removeFileRaw cstring path

export removeFile

when isMainModule:
  removeFile "asdasdsad"

