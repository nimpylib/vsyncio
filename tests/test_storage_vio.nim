
import std/unittest

const Js = defined(js)
{.define: vio.}

import pkg/jscompat/utils/conditions
import pkg/jscompat/os
import vsyncio as nio

const fn = "viaOpen"
suite "`open` routes to the configured backend":
  test "roundtrip via open":
    nio.setVSyncioBackend newInMemVIOBackend()
    defer: nio.setVSyncioBackend nil
    when not Pure:
      require not fileExistsCompat(fn)
    var f = nio.open(fn, fmWrite)
    f.write "via open"
    f.close()
    when not Pure:
      check not fileExistsCompat(fn)
    var g = nio.open(fn, fmRead)
    check g.readAll() == "via open"
    g.close()

  when Pure:
    test "without any storage available, open fails instead of crashing":
      nio.setVSyncioBackend jsNull
      let hadStorage = not nio.getLocalStorage().isNil or
        not nio.getSessionStorage().isNil
      if not hadStorage:
        var f: nio.File
        check not nio.open(f, "whatever", fmRead)

