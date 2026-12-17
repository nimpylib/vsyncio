
import std/unittest
const Js = defined(js)
assert not Js
{.define: vio.}

import vsyncio as vio

proc toNimStr(s: cstring): string {.used, exportc: "my_cstrToNimstr".} = $s

var obj{.exportc.} = VsyncioBackend()

{.emit: """
typedef char* cstring;
typedef VsyncioBackendObj* B;
NIM_EXTERNC NimStringV2 getItem(B b, cstring k) {
  return my_cstrToNimstr(k);
}
NIM_EXTERNC void setItem(B b, cstring k, NimStringV2 v) {}
NIM_EXTERNC void removeItem(B b, cstring k) {}
NIM_EXTERNC bool hasItem(B b, cstring k) {return true;}

extern B obj;
#define st(f) obj->f = f;
NIM_EXTERNC void init() {
  st(getItem)
  st(setItem)
  st(removeItem)
  st(hasItem)
}
#undef st
""".}
proc init {.noconv, importc, nodecl.}

init()
setVSyncioBackend obj

test "t":
  check vio.open("key", fmRead).readAll() == "key"

