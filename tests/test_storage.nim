## Test for `VirtFileIO` (raw IO over a configured JS/native object) and the
## builtin `localStorage`/`sessionStorage` backends.
##
## Run:
## - node: see nimble task `testJs`
## - Deno: see nimble task `testDeno`
## - `nim js -r -d:jspure tests/test_storage.nim` (routes `open` to storage)
import std/unittest
const Js = defined(js)
when Js:
  import std/jsffi

import vsyncio as nio
import vsyncio/fileimpl/bufferedio
import vsyncio/fileimpl/rawio/virt

when Js:
  proc newBrokenBackend(): JsObject {.importjs: "({getItem: () => null})".}

let sim = newInMemVIOBackend()

suite "storage backend":
  test "write, then reopen for read":
    var f = newVirtFileIO(sim, "f1", fmWrite)
    f.write("hello world")
    check f.getFilePos() == 11
    check f.getFileSize() == 11
    f.close()
    var g = newVirtFileIO(sim, "f1", fmRead)
    check g.getFilePos() == 0
    check g.getFileSize() == 11
    check g.readAll() == "hello world"
    check g.endOfFile()
    g.setFilePos(6)
    check g.readAll() == "world"
    g.close()
    check hasItem(sim, cstring"f1")

  test "fmWrite truncates the existing entry":
    var f = newVirtFileIO(sim, "f1", fmWrite)
    check f.getFileSize() == 0
    f.write("AB")
    f.close()
    var g = newVirtFileIO(sim, "f1", fmRead)
    check g.readAll() == "AB"
    g.close()

  test "binary content (incl. NULs and all byte values) round-trips exactly":
    var content: string
    for b in 0 .. 255:
      content.add chr(b.uint8)
    content.add "mid\0null\0end"
    var f = newVirtFileIO(sim, "bin", fmWrite)
    f.write(content)
    check f.getFilePos() == content.len
    f.close()
    var g = newVirtFileIO(sim, "bin", fmRead)
    check g.getFileSize() == content.len
    check g.readAll() == content
    g.close()

  test "seek semantics":
    var f = newVirtFileIO(sim, "seek", fmWrite)
    f.write("abcdef")
    f.close()
    var g = newVirtFileIO(sim, "seek", fmReadWriteExisting)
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
    var f = newVirtFileIO(sim, "wo", fmWrite)
    f.write("x")
    expect IOError:
      discard f.readAll()
    f.close()
    var g = newVirtFileIO(sim, "wo", fmRead)
    expect IOError:
      g.write("y")
    g.close()

  test "seek beyond end, then write: the gap is NUL-filled":
    var f = newVirtFileIO(sim, "pad", fmWrite)
    f.setFilePos(3)
    f.write("X")
    check f.getFileSize() == 4
    f.close()
    var g = newVirtFileIO(sim, "pad", fmRead)
    check g.readAll() == "\0\0\0X"
    g.close()

  test "operations on a closed file raise":
    var f = newVirtFileIO(sim, "closed", fmWrite)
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
      discard newVirtFileIO(nil, "x")
    when Js:
      let broken = newBrokenBackend()
      expect IOError:
        discard newVirtFileIO(broken, "x")

  test "opening a missing entry raises, like std/syncio":
    expect IOError:
      discard newVirtFileIO(sim, "no-such-key", fmRead)
    expect IOError:
      discard newVirtFileIO(sim, "no-such-key", fmReadWriteExisting)

  test "buffered layer over the raw storage file":
    var f = new[BufferedIOBase](newVirtFileIO(sim, "bf", fmWrite))
    f.write "some long line\nand another\n"
    check f.getFilePos() == 27
    f.close()
    var g = new[BufferedIOBase](newVirtFileIO(sim, "bf", fmRead))
    check g.readLine() == "some long line"
    check g.readLine() == "and another"
    check g.endOfFile()
    g.close()

  test "larger content through the default buffering (splice correctness)":
    var payload: string
    for i in 0 ..< 200_000:
      payload.add chr(uint8(i and 0xff))
    var f = new[BufferedIOBase](newVirtFileIO(sim, "big", fmWrite))
    f.write payload
    f.close()
    var g = new[BufferedIOBase](newVirtFileIO(sim, "big", fmRead))
    check g.readAll() == payload
    g.close()


