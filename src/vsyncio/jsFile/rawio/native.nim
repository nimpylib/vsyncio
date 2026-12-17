## not available on js
##
## For Js backend, ref ./nodeno.nim
import std/macros
import std/syncio

import ../../private/consts
import ../../extra/truncate
import ../../extraMeth/private/native_flush

import ../iobase
import ./fileio
export iobase

type
  NativeFileIO* = ref object of FileIO
    file: syncio.File
    mode: FileMode

macro genSyncioFwds(defs: untyped): untyped =
  result = newStmtList()
  for def in defs:
    def.expectKind nnkProcDef
    let name = def[0]
    let nameStr = name.strVal
    let params = def[3]
    let self = params[1][0]
    let target = ident nameStr
    var call = newCall(target,
      nnkDotExpr.newTree(self, ident"file")
    )
    for i in 2 ..< params.len:
      let p = params[i]
      p.expectKind nnkIdentDefs
      call.add p[0]
    let expName = nnkPostfix.newTree(ident"*", name)
    result.add nnkMethodDef.newTree(
      expName, def[1], def[2], params, def[4], def[5], call
    )

genSyncioFwds:
  proc readBuffer(f: NativeFileIO; buffer: NPointer; len: Natural): int {.raises: [IOError].}
  proc writeBuffer(f: NativeFileIO; buffer: NPointer; len: Natural): int {.raises: [IOError].}
  proc getFilePos(f: NativeFileIO): int64 {.raises: [IOError].}
  proc getFileSize(f: NativeFileIO): int64 {.raises: [IOError].}
  proc flush(f: NativeFileIO) {.raises: [IOError].}

method setFilePos*(f: NativeFileIO; pos: int64,
    rel: FileSeekPos = fspSet) {.raises: [IOError].} =
  syncio.setFilePos(f.file, pos, rel)
  f.filePos = f.getFilePos()
  f.posIsSet = true

method close*(f: NativeFileIO) {.raises: [].} =
  if not f.closed:
    if not f.file.isNil:
      syncio.close f.file
  procCall(RawIOBase(f).close())

method truncate*(f: NativeFileIO; size = f.getFilePos()): int64 =
  syncio.flushFile f.file
  ftruncate(f.getFileHandle().int, int size)
  size

proc init(f: NativeFileIO; file: syncio.File; name: string; mode: FileMode;
    fd: FileHandle) =
  f.file = file
  f.name = name
  f.mode = mode
  f.fd = fd
  f.writable = mode != fmRead

proc newNativeFileIO*(file: syncio.File; name: string;
    mode: FileMode = fmRead): NativeFileIO =
  if file.isNil:
    raise newException(IOError, "the syncio.File is nil")
  result = NativeFileIO()
  result.init(file, name, mode, syncio.getFileHandle(file))

proc newNativeFileIO*(filename: string; mode: FileMode = fmRead): NativeFileIO =
  let file = syncio.open(filename, mode)
  result = newNativeFileIO(file, filename, mode)

proc newNativeFileIO*(fd: FileHandle; name: string;
    mode: FileMode = fmRead): NativeFileIO =
  var file: syncio.File
  if not syncio.open(file, fd, mode):
    raise newException(IOError, "cannot open: " & name)
  newNativeFileIO(file, name, mode)

