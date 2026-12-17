
import std/unittest

import vsyncio as nio

suite "localStorage, sessionStorage":
  test "localStorage, when available at runtime":
    let ls = nio.getLocalStorage()
    if ls.isNil:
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
    if ss.isNil:
      skip()
    else:
      var f = nio.newSessionStorageFileIO("vsyncio-test", fmWrite)
      f.write "ss content"
      f.close()
      var g = nio.newSessionStorageFileIO("vsyncio-test", fmRead)
      check g.readAll() == "ss content"
      g.close()
      ss.removeItem "vsyncio-test"

