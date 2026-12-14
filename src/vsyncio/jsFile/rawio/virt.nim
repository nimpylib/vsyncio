## Raw file IO over a user-configured native object, mirroring Python's
## `io.FileIO` shape for backends where no real filesystem exists
## (e.g. browser/karax builds), or wherever a provided storage should
## back a file.
##
## The backend is any native object providing the WebStorage `Storage`
## functions `getItem(key)`, `setItem(key, value)` and `removeItem(key)`
## (and optional `hasItem(key)`),
## so for js, the builtin `localStorage`/`sessionStorage` can be passed as-is
## (see `newLocalStorageFileIO`_ / `newSessionStorageFileIO`_), and any
## custom object with those functions (e.g. a `newInMemoryBackend`_)
##
## NOTE: IndexedDB-backed adapter cannot be used as they're async
##
## The whole file content is stored as a single string under the storage
## key `name`, one char code unit per byte, so arbitrary binary content
## round-trips exactly.  Every raw read/write re-fetches the stored
## string, so one operation costs O(content size); wrap the raw file in
## a `BufferedIOBase` to chunk the access.

const Js = defined(js)
when Js:
  import std/jsffi
  import pkg/jscompat/utils/[jstypedarrays, jsarraybuffer]
  import pkg/jscompat/utils/catchJsErr
import std/tables

import pkg/handy_sugars/assumes
import pkg/pyerrors/oserr
import pkg/errno

import ../../private/[consts, conditions]
import ../../extra/removeFileLib

import ../iobase
import ./fileio

{.pragma: Pra, raises: [].}
when Js:
  type ItemResult* = cstring
else:
  type ItemResult* = string
type
  Backend{.pure, inheritable.} = ref object
    getItem*: proc(key: cstring): ItemResult {.Pra.}
    setItem*: proc(key: cstring, value: ItemResult) {.Pra.}
    removeItem*: proc(key: cstring) {.Pra.}
    hasItemImpl{.exportc: "hasItem".}: proc(key: cstring): bool {.Pra.}  ## nilable on Js

  MemBackend = ref object of Backend
    mem: Table[cstring, ItemResult]

  VirtFileIO* = ref object of FileIO
    ## A `FileIO` whose operations are delegated to the functions of a
    ## configured JS object (`backend`).
    backend: Backend
    mode: FileMode  # opening mode; decides read/write/append semantics
 
when Js:
  # currently a must, as hasItemImpl `export` as "hasItem"
  proc jsHasItemOpt(o: JsObject; key: cstring): JsObject {.importjs: "#.hasItem?.(#)".}
  proc hasItem(o: JsObject; key: cstring): bool =
    let res = jsHasItemOpt(o, key)
    if res.isUndefined: o.getItem(key).isNull.not
    else: res.to bool
  proc backendHasStorageFns(o: JsObject): bool =
    template isJsFunc(name): bool =
      proc `backend name`(o: JsObject): JsObject {.importjs: "#." & astToStr(name).}
      jsTypeOf(`backend name` o) == cstring"function"
    isJsFunc(getItem) and isJsFunc(setItem) and isJsFunc(removeItem)
  converter jsToBackend*(backend: JsObject): Backend =
    assert not backend.isUndefined
    if backend.isNull:
      raise newException(IOError, "the backend JS object is null")
    if not backendHasStorageFns backend:
      raise newException(IOError,
        "the backend JS object must provide getItem/setItem/removeItem functions")
    backend.to Backend

proc hasItem*(o: Backend; key: cstring): bool =
  when Js:
    o.toJs.hasItem key
  else:
    o.hasItemImpl(key)
 
template mayCatchErr(body) =
  when Js:
    jsTryAsError IOError:
      body
  else:
    body

proc newVirtFileIO*(backend: Backend; name: string;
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
  ##
  if backend.isNil:
    raise newException(IOError, "the backend object is nil")
  result = VirtFileIO(backend: backend, name: name, fd: fd,
    mode: mode, writable: mode != fmRead)
  case mode
  of fmRead, fmReadWriteExisting:
    var missing = false
    mayCatchErr:
      missing = not backend.hasItem(cstring name)
    if missing:
      setErrno ENOENT
      raise newException(IOError, "cannot open: " & name)
  of fmWrite, fmReadWrite:
    mayCatchErr:
      backend.removeItem(cstring name)  # truncate
  of fmAppend:
    result.filePos = result.getFileSize()

when Js:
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

proc newInMemoryBackend*: Backend =
  let res = MemBackend()
  res.getItem = proc (k: cstring): ItemResult {.Pra.} = KeyError!res.mem[k]
  res.hasItemImpl = proc (k: cstring): bool {.Pra.} = res.mem.contains k
  res.setItem = proc (k: cstring, v: ItemResult) {.Pra.} = res.mem[k] = v
  res.removeItem = proc (k: cstring) {.Pra.} = res.mem.del k
  return res

when Js:
  # JS-side plumbing over the stored string, whose each code unit holds one
  # byte, so arbitrary binary content round-trips exactly.
  proc taToJsStrImpl(buf: TypedArray[uint8, auto]): cstring {.importjs: "String.fromCharCode.apply(null, #)".}
  proc taToJsStr(buf: TypedArray[uint8, auto]; a, b: int): cstring =
    let t = buf.subarray(a, b)
    result = ""
    const HUNK = 4096  # I tested 409600 and it errored: RangeError: Maximum call stack size exceeded
    for i in countup(0, t.len, HUNK):
      result.add taToJsStrImpl(t.subarray(i, i+HUNK))
  proc setStrSlice(buf: TypedArray[uint8, auto]; s: cstring; a, b, offset: int) {.
      importjs: "#.set(Array.from(#.substring(#, #), (c) => c.charCodeAt(0)), #)".}

when Js:
  proc strSlice(s: cstring; a, b: int): cstring {.importjs: "#.slice(#, #)".}
  proc `&`(x, y: cstring): cstring {.importjs: "# + #".}
  proc `[]`(s: cstring; sli: Slice[int]): cstring = s.strSlice(sli.a, sli.b + 1)
  proc `[]`(s: cstring; a: int, b: BackwardsIndex): cstring = s[a..(int(b)-1)]
  proc nulStr(n: int): cstring {.importjs: "'\\0'.repeat(#)".}
else:
  proc nulStr(n: int): string = newString(n)

using f: VirtFileIO

proc checkOpen(f) {.raises: [IOError].} =
  if f.closed:
    raise newException(IOError, ioOnClosedErrMsg)

proc getContent(f): ItemResult =
  ## whole file content as stored by the backend; "" when the key is missing
  result = ""
  let k = cstring f.name
  mayCatchErr:
    if f.backend.hasItem(k):
      result = f.backend.getItem(k)

proc setContent(f; content: ItemResult) =
  mayCatchErr:
    f.backend.setItem(cstring f.name, content)

method readBuffer*(f; buf: NPointer, len: Natural): int {.
    raises: [IOError].} =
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
  const offset = 0
  when Js:
    buf.asDataViewIt:
      uint8ArrayView(it, len).setStrSlice(content, pos, pos + n, offset)
  else:
    copyMem(buf.withOffset(offset), content[pos].addr, n)
  f.filePos.inc n
  result = n

method writeBuffer*(f; buf: NPointer, len: Natural): int {.
    raises: [IOError].} =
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
  when Js:
    var data: cstring
    buf.asDataViewIt:
      data = uint8ArrayView(it, len).taToJsStr(0, len)
    data = content[0 ..< pos] & data
  else:
    var data = content[0..<pos]
    data.add buf, len
  f.setContent(data & content[pos ..< content.len])
  f.filePos.inc len
  result = len

method getFileSize*(f): int64 =
  ## bytes currently stored under the file's key
  checkOpen f
  int64 f.getContent().len

method isatty*(f): bool {.raises: [].} =
  ## storage files are never terminal devices
  false

method truncate*(f; size = f.getFilePos()): int64 =
  let s = f.getContent()
  f.setContent(s[0 ..< int size])
  size

var configuredBackend = default Backend

proc removeFileViaBackend(path: cstring) {.noconv, raises: [OSError].} =
  ## `removeFile` impl while a virtual storage backend is configured.
  ## NOTE: it consults `configuredBackend` at call time, as `noconv`
  ##   procs cannot capture it
  let o = configuredBackend
  if o.isNil:
    # backend cleared: fall back to the platform default
    removeFileRaw(path)
  else:
    if not o.hasItem(path):
      raise newException(FileNotFoundError, strerror(ENOENT))
    o.removeItem(path)

when Js or useVIO or defined(nimdoc):
  proc setVSyncioBackend*(o: Backend) =
    ## only available on native build with -d:vio
    ## EXT: set the object used by `open` on \
    ## pure-JS targets (browser/karax) or virtual filesystem.
    ## Configure it with any object providing the `Storage` functions; \
    ## when left nil, `open` falls back to:
    ## - when JS: `getLocalStorage`_, then `getSessionStorage`_.
    ## - native with vio option on: `newInMemoryBackend`_
    configuredBackend = o
    set_removeFileImpl removeFileViaBackend

proc getVSyncioBackend*(): Backend =
  ## the backend `open` uses on virtual syncio:
  ## `configuredBackend`_ when set, else the first builtin storage available
  if not configuredBackend.isNil:
    return configuredBackend
  when Js:
    let ls = getLocalStorage()
    if not ls.isNil:
      return ls
    getSessionStorage()
  else:
    newInMemoryBackend()

