
import std/unittest

import vsyncio as nio
import vsyncio/extraMeth/m_truncate
import vsyncio/extra/openWithBuffering

import ./utils

proc writeBytes(s: string) =
  var f = nio.open(filename, fmWrite)
  f.write(s)
  f.close()

suite "truncate":
  tearDown:
    removeFile(filename)

  test "shrink keeps the leading bytes":
    writeBytes("abcdef")
    var f = nio.open(filename, fmReadWriteExisting)
    check f.truncate(3) == 3
    f.close()
    check readFileCompat(filename) == "abc"

  test "grow zero-fills the tail":
    writeBytes("abc")
    var f = nio.open(filename, fmReadWriteExisting)
    check f.truncate(6) == 6
    f.close()
    check readFileCompat(filename) == "abc\0\0\0"

  test "default size truncates at the current position":
    writeBytes("abcdef")
    var f = nio.open(filename, fmReadWriteExisting)
    f.setFilePos(2)
    check f.truncate() == 2
    f.close()
    check readFileCompat(filename) == "ab"

  test "truncate to zero empties the file":
    writeBytes("abcdef")
    var f = nio.open(filename, fmReadWriteExisting)
    check f.truncate(0) == 0
    f.close()
    check readFileCompat(filename) == ""

  test "raw (unbuffered) file":
    writeBytes("abc")
    var f = open(filename, fmReadWriteExisting, buffering = 0)
    check f.truncate(1) == 1
    f.close()
    check readFileCompat(filename) == "a"

  test "truncating a read-only file raises":
    writeBytes("abc")
    var f = nio.open(filename, fmRead)
    defer: f.close()
    expect OSError:
      f.truncate(0)
