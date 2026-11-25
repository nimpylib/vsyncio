## Test for `VirtFileIO` (raw IO over a configured JS object) and the
## builtin `localStorage`/`sessionStorage` backends.
##
## Run:
## - node: see nimble task `testJs`
## - Deno: see nimble task `testDeno`
## - `nim js -r -d:jspure tests/jstest_storage.nim` (routes `open` to storage)
import std/unittest
import std/jsffi

import vsyncio as nio
import vsyncio/jsFile/bufferedio

# a simulated backend: any JS object with getItem/setItem/removeItem
proc newSimBackend(): JsObject = {.emit: """
  const st = new Map();
  return {
    getItem: (k) => st.get(k) ?? null,
    setItem: (k, v) => st.set(k, v),
    removeItem: (k) => st.delete(k),
    hasItem: (k) => st.has(k)
  };
""".}
proc newBrokenBackend(): JsObject {.importjs: "({getItem: () => null})".}

let sim = newSimBackend()

suite "storage backend":
  test "write, then reopen for read":
    var f = nio.newVirtFileIO(sim, "f1", fmWrite)
    f.write("hello world")
    check f.getFilePos() == 11
    check f.getFileSize() == 11
    f.close()
    var g = nio.newVirtFileIO(sim, "f1", fmRead)
    check g.getFilePos() == 0
    check g.getFileSize() == 11
    check g.readAll() == "hello world"
    check g.endOfFile()
    g.setFilePos(6)
    check g.readAll() == "world"
    g.close()
    check hasItem(sim, cstring"f1")

  test "fmWrite truncates the existing entry":
    var f = nio.newVirtFileIO(sim, "f1", fmWrite)
    check f.getFileSize() == 0
    f.write("AB")
    f.close()
    var g = nio.newVirtFileIO(sim, "f1", fmRead)
    check g.readAll() == "AB"
    g.close()

  test "binary content (incl. NULs and all byte values) round-trips exactly":
    var content: string
    for b in 0 .. 255:
      content.add chr(b.uint8)
    content.add "mid\0null\0end"
    var f = nio.newVirtFileIO(sim, "bin", fmWrite)
    f.write(content)
    check f.getFilePos() == content.len
    f.close()
    var g = nio.newVirtFileIO(sim, "bin", fmRead)
    check g.getFileSize() == content.len
    check g.readAll() == content
    g.close()

  test "seek semantics":
    var f = nio.newVirtFileIO(sim, "seek", fmWrite)
    f.write("abcdef")
    f.close()
    var g = nio.newVirtFileIO(sim, "seek", fmReadWriteExisting)
    g.setFilePos(2)
    check g.getFilePos() == 2
    g.setFilePos(1, fspCur)
    check g.getFilePos() == 3
    g.setFilePos(-1, fspEnd)
    check g.getFilePos() == 5
    check g.readChar() == 'f'
    check g.endOfFile()
    g.close()

  test "reading a write-only file / writing a read-only file raises":
    var f = nio.newVirtFileIO(sim, "wo", fmWrite)
    f.write("x")
    expect IOError:
      discard f.readAll()
    f.close()
    var g = nio.newVirtFileIO(sim, "wo", fmRead)
    expect IOError:
      g.write("y")
    g.close()

  test "seek beyond end, then write: the gap is NUL-filled":
    var f = nio.newVirtFileIO(sim, "pad", fmWrite)
    f.setFilePos(3)
    f.write("X")
    check f.getFileSize() == 4
    f.close()
    var g = nio.newVirtFileIO(sim, "pad", fmRead)
    check g.readAll() == "\0\0\0X"
    g.close()

  test "operations on a closed file raise":
    var f = nio.newVirtFileIO(sim, "closed", fmWrite)
    f.write("data")
    f.close()
    expect IOError:
      f.write("x")
    expect IOError:
      discard f.getFileSize()
    expect IOError:
      f.flush()

  test "constructor validation of the configured object":
    expect IOError:
      discard nio.newVirtFileIO(jsNull, "x")
    let broken = newBrokenBackend()
    expect IOError:
      discard nio.newVirtFileIO(broken, "x")

  test "opening a missing entry raises, like std/syncio":
    expect IOError:
      discard nio.newVirtFileIO(sim, "no-such-key", fmRead)
    expect IOError:
      discard nio.newVirtFileIO(sim, "no-such-key", fmReadWriteExisting)

  test "buffered layer over the raw storage file":
    var f = new[BufferedIOBase](nio.newVirtFileIO(sim, "bf", fmWrite))
    f.write "some long line\nand another\n"
    check f.getFilePos() == 27
    f.close()
    var g = new[BufferedIOBase](nio.newVirtFileIO(sim, "bf", fmRead))
    check g.readLine() == "some long line"
    check g.readLine() == "and another"
    check g.endOfFile()
    g.close()

  test "larger content through the default buffering (splice correctness)":
    var payload: string
    for i in 0 ..< 200_000:
      payload.add chr(uint8(i and 0xff))
    var f = new[BufferedIOBase](nio.newVirtFileIO(sim, "big", fmWrite))
    f.write payload
    f.close()
    var g = new[BufferedIOBase](nio.newVirtFileIO(sim, "big", fmRead))
    check g.readAll() == payload
    g.close()

  test "localStorage, when available at runtime":
    let ls = nio.getLocalStorage()
    if ls.isNull:
      skip()
    else:
      var f = nio.newLocalStorageFileIO("vsyncio-test", fmWrite)
      f.write "ls content"
      f.close()
      var g = nio.newLocalStorageFileIO("vsyncio-test", fmRead)
      check g.readAll() == "ls content"
      g.close()
      ls.removeItem "vsyncio-test"

  test "sessionStorage, when available at runtime":
    let ss = nio.getSessionStorage()
    if ss.isNull:
      skip()
    else:
      var f = nio.newSessionStorageFileIO("vsyncio-test", fmWrite)
      f.write "ss content"
      f.close()
      var g = nio.newSessionStorageFileIO("vsyncio-test", fmRead)
      check g.readAll() == "ss content"
      g.close()
      ss.removeItem "vsyncio-test"

when defined(jspure) or defined(jsAlert) or defined(karax):
  suite "`open` routes to the configured backend on pure-JS targets":
    test "roundtrip via open":
      nio.setVSyncioBackend newSimBackend()
      var f = nio.open("viaOpen", fmWrite)
      f.write "via open"
      f.close()
      var g = nio.open("viaOpen", fmRead)
      check g.readAll() == "via open"
      g.close()

    test "without any storage available, open fails instead of crashing":
      nio.setVSyncioBackend jsNull
      let hadStorage = not nio.getLocalStorage().isNull or
        not nio.getSessionStorage().isNull
      if not hadStorage:
        var f: nio.File
        check not nio.open(f, "whatever", fmRead)

