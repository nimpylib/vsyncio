# Package

version       = "0.1.0"
author        = "litlighilit"
description   = "like std/syncio but sup js and overwrite io op"
license       = "MIT"
srcDir        = "src"


# Dependencies

requires "nim > 2.0.8"

var pylibPre = "https://github.com/nimpylib"
let envVal = getEnv("NIMPYLIB_PKGS_BARE_PREFIX")
if envVal != "": pylibPre = ""
#if pylibPre == Def: pylibPre = ""
elif pylibPre[^1] != '/':
  pylibPre.add '/'
template pylib(x, ver) =
  requires if pylibPre == "": x & ver
           else: pylibPre & x

pylib "handy_sugars", " ^= 0.1.0"
pylib "pyerrors", " ^= 0.1.0"
pylib "jscompat", " ^= 0.1.11"
pylib "jsbuiltins", " ^= 0.1.0"
pylib "errno", " ^= 0.1.0"
pylib "pyosstat", " ^= 0.1.0"


import std/[algorithm, os]

proc testFiles(): seq[string] =
  for kind, path in walkDir("tests"):
    if kind == pcFile:
      let t = path.splitFile
      if t.name[0] == 't' and t.ext == ".nim":
        result.add path
  result.sort()
task t, "t": echo testFiles()

proc runJs(node, args: string, define = node) =
  for testFile in testFiles():
    let tup = testFile.splitFile
    let
      name = tup.name
      dir = tup.dir
    let output =  dir / (name & '.' & node & ".js")
    exec "nim js --hints:off -d:"&define & ' ' & quoteShell("-o:" & output) & ' ' & quoteShell(testFile)
    exec node & ' ' & args & ' ' &
      quoteShell(output)
  when defined(posix):
    exec "sh tests/test_stdin_readline.sh " & node
task testJs, "Test Node.js backend":
  runJs "node", "--localstorage-file=" & getTempDir() / "test-vsyncio.sqlite3", "nodejs"
task testDeno, "Test Deno backend":
  runJs "deno", "run --allow-read --allow-write"

