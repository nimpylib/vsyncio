## Raw file IO over a user-configured JS object, mirroring Python's
## `io.FileIO` shape for backends where no real filesystem exists
## (browser/karax builds), or wherever a JS-provided storage should
## back a file.
##
## The backend is any JS object providing the WebStorage `Storage`
## functions `getItem(key)`, `setItem(key, value)` and `removeItem(key)`
## (and optional `hasItem(key)`),
## so the builtin `localStorage`/`sessionStorage` can be passed as-is
## (see `newLocalStorageFileIO`_ / `newSessionStorageFileIO`_), and any
## custom object with those functions (e.g. a `Map`-based shim
## ) can be configured as well.
##
## NOTE: IndexedDB-backed adapter cannot be used as they're async
##
## The whole file content is stored as a single string under the storage
## key `name`, one char code unit per byte, so arbitrary binary content
## round-trips exactly.  Every raw read/write re-fetches the stored
## string, so one operation costs O(content size); wrap the raw file in
## a `BufferedIOBase` to chunk the access.

import std/jsffi

import pkg/pyerrors/oserr
import pkg/errno
import pkg/jscompat/utils/[jstypedarrays, jsarraybuffer]

import ../../private/[jsutils, consts]
import ../../extra/removeFileLib
import ../private/macros
import ../iobase
import ./fileio

shallowFileHandle  # shadow system's syncio.FileHandle

{.pragma: Pra, raises: [].}
type
  Backend{.pure.} = ref object
    getItem*: proc(key: cstring): cstring {.Pra.}
    setItem*: proc(key, value: cstring) {.Pra.}
    removeItem*: proc(key: cstring) {.Pra.}

  VirtFileIO* = ref object of FileIO
    ## A `FileIO` whose operations are delegated to the functions of a
    ## configured JS object (`backend`).
    backend: Backend
    mode: FileMode  # opening mode; decides read/write/append semantics

proc hasItemImpl(o: JsObject; key: cstring): JsObject {.importjs: "#.hasItem?.(#)".}
proc hasItem*(o: JsObject; key: cstring): bool =
  let res = o.hasItemImpl key
  if res.isUndefined: o.getItem(key).isNull.not
  else: res.to bool
proc hasItem*(o: Backend; key: cstring): bool = o.toJs.hasItem key
 
proc backendHasStorageFns(o: JsObject): bool =
  template isJsFunc(name): bool =
    proc `backend name`(o: JsObject): JsObject {.importjs: "#." & astToStr(name).}
    jsTypeOf(`backend name` o) == cstring"function"
  isJsFunc(getItem) and isJsFunc(setItem) and isJsFunc(removeItem)

proc newVirtFileIO*(backend: Backend|JsObject; name: string;
    mode: FileMode = fmRead; fd = FileHandle(-1)): VirtFileIO =
  ## Opens `name` as a raw file stored on `backend`, the configured JS
  ## object.
  ##
  ## `backend` must provide the `Storage` functions
  ## `getItem`/`setItem`/`removeItem`, so `localStorage`/`sessionStorage`
  ## (or any custom object with those functions) work as-is; `name`
  ## doubles as the storage key holding the whole file content.  Like
  ## `std/syncio.open`, `fmRead`/`fmReadWriteExisting` require an
  ## existing entry, `fmWrite`/`fmReadWrite` truncate it, and `fmAppend`
  ## starts at the end.  `fd` is only a fake handle kept for
  ## `getFileHandle` (e.g. stdio dispatch); there is no real descriptor.
  when backend is Backend:
    if backend.isNil:
      raise newException(IOError, "the backend object is nil")
  else:
    assert not backend.isUndefined
    if backend.isNull:
      raise newException(IOError, "the backend JS object is null")
    if not backendHasStorageFns backend:
      raise newException(IOError,
        "the backend JS object must provide getItem/setItem/removeItem functions")
    let backend = backend.to Backend
  result = VirtFileIO(backend: backend, name: name, fd: fd,
    mode: mode, writable: mode != fmRead)
  case mode
  of fmRead, fmReadWriteExisting:
    var missing = false
    jsTryAsError IOError:
      missing = not backend.hasItem(cstring name)
    if missing:
      setErrno ENOENT
      raise newException(IOError, "cannot open: " & name)
  of fmWrite, fmReadWrite:
    jsTryAsError IOError:
      backend.removeItem(cstring name)  # truncate
  of fmAppend:
    result.filePos = result.getFileSize()

template gen(localStorage) =
  const sname = astToStr(localStorage)
  proc `get localStorage`*(): Backend {.
      importjs: "(typeof "&sname&" === 'undefined' ? null : "&sname&")".}
    ## the builtin `XxxStorage` backend, `null` when unavailable at runtime

  proc `new localStorage FileIO`*(name: string; mode: FileMode = fmRead): VirtFileIO =
    ## Opens `name` as a raw file stored on the builtin `localStorage`;
    ## raises `IOError` when `localStorage` is unavailable.
    let backend = `get localStorage`()
    if backend.isNil:
      raise newException(IOError, sname&" is not available")
    newVirtFileIO(backend, name, mode)

gen localStorage
gen sessionStorage


# JS-side plumbing over the stored string, whose each code unit holds one
#   byte, so arbitrary binary content round-trips exactly.
proc taToJsStrImpl(buf: TypedArray[uint8, auto]): cstring {.importjs: "String.fromCharCode.apply(null, #)".}
proc taToJsStr(buf: TypedArray[uint8, auto]; a, b: int): cstring =
  let t = buf.subarray(a, b)
  result = ""
  const HUNK = 4096  # I tested 409600 and it errored: RangeError: Maximum call stack size exceeded
  for i in countup(0, t.len, HUNK):
    result.add taToJsStrImpl(t.subarray(i, i+HUNK))
proc setStrSlice(buf: TypedArray[uint8, auto]; s: cstring; a, b, offset: int) {.
    importjs: "#.set(Array.from(#.substring(#, #), (c) => c.charCodeAt(0)), #)".}
proc jsStrSlice(s: cstring; a, b: int): cstring {.importjs: "#.slice(#, #)".}
proc nulStr(n: int): cstring {.importjs: "'\\0'.repeat(#)".}

using f: VirtFileIO

proc checkOpen(f) {.raises: [IOError].} =
  if f.closed:
    raise newException(IOError, ioOnClosedErrMsg)

proc getContent(f): cstring {.raises: [IOError].} =
  ## whole file content as stored by the backend; "" when the key is missing
  result = ""
  jsTryAsError IOError:
    let res = f.backend.getItem(cstring f.name)
    if not res.isNil:
      result = res

proc setContent(f; content: cstring) {.raises: [IOError].} =
  jsTryAsError IOError:
    f.backend.setItem(cstring f.name, content)

method read*(f; buf: TypedArray[uint8, auto]; offset, len: int): int {.
    raises: [IOError], expBufInArr.} =
  ## Reads up to `len` bytes stored at `getFilePos` into `buf[offset..]`,
  ## returning a short count at EOF.
  checkOpen f
  if f.mode in {fmWrite, fmAppend}:
    raise newException(IOError, "file not open for reading")
  if f.filePos < 0:
    raise newException(IOError, "negative seek position")
  let content = f.getContent()
  let pos = int f.filePos
  if pos >= content.len: return 0
  let n = min(len, content.len - pos)
  buf.setStrSlice(content, pos, pos + n, offset)
  f.filePos.inc n
  result = n

method write*(f; buf: TypedArray[uint8, auto]; offset, len: int): int {.
    raises: [IOError], expBufInArr.} =
  ## Splices the `len` bytes of `buf[offset..]` into the stored string
  ## at `getFilePos` (always at the end for `fmAppend`), extending the
  ## file as needed.
  checkOpen f
  if f.mode == fmRead:
    raise newException(IOError, "file not open for writing")
  if len == 0: return 0
  var content = f.getContent()
  if f.mode == fmAppend:
    f.filePos = int64 content.len
  if f.filePos < 0:
    raise newException(IOError, "negative seek position")
  let pos = int f.filePos
  if pos > content.len:
    # seek beyond end, then write: the gap is NUL-filled
    content = content & nulStr(pos - content.len)
  let data = buf.taToJsStr(offset, offset + len)
  f.setContent(jsStrSlice(content, 0, pos) & data &
    jsStrSlice(content, pos, content.len))
  f.filePos.inc len
  result = len

method getFileSize*(f): int64 {.raises: [IOError].} =
  ## bytes currently stored under the file's key
  checkOpen f
  int64 f.getContent().len

method isatty*(f): bool {.raises: [].} =
  ## storage files are never terminal devices
  false

method truncate*(f; size = f.getFilePos()): int64 =
  let s = f.getContent()
  f.setContent(jsStrSlice(s, 0, size.cint))
  size

var configuredBackend = default Backend

proc removeFileViaBackend(path: cstring) {.noconv, raises: [OSError].} =
  ## `removeFile` impl while a JS storage backend is configured.
  ## NOTE: it consults `configuredBackend` at call time, as `noconv`
  ##   procs cannot capture it
  let o = configuredBackend
  if o.isNil:
    # backend cleared: fall back to the platform default
    catchJsErrAndRaise block:
      removeFileRaw(path)
  else:
    if not o.hasItem(path):
      raise newException(FileNotFoundError, strerror(ENOENT))
    o.removeItem(path)

proc setVSyncioBackend*(o: Backend) =
  ## EXT: set the JS object used by `open` on \
  ## pure-JS targets (browser/karax), where no real filesystem exists. \
  ## Configure it with any object providing the `Storage` functions; \
  ## when left null, `open` falls back to `getLocalStorage`_, then \
  ## `getSessionStorage`_.
  configuredBackend = o
  set_removeFileImpl removeFileViaBackend

proc getVSyncioBackend*(): Backend =
  ## the backend `open` uses on pure-JS targets:
  ## `configuredBackend`_ when set, else the first builtin storage available
  if not configuredBackend.isNil:
    return configuredBackend
  let ls = getLocalStorage()
  if not ls.isNil:
    return ls
  getSessionStorage()

