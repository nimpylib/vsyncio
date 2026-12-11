
import std/macros

const DW = defined(windows)
const Js = defined(js)

when Js:
  import pkg/jsbuiltins/denoAttrs

macro pwULexp(i; header: string = "<fcntl.h>") =
  ## POSIX/Windows `importc` and export
  ## add prefix underline when `importc` under Windows
  when Js:
    result = quote do:
      let `i`*{.importNode(fs, constants.`i`).}: cint
  else:
    let
      strv = i.strVal
      cn = when DW: '_' & strv else: strv
      cnn = newLit cn
    result = quote do:
      let `i`*{.importc: `cnn`, header: `header`.}: cint

pwULexp O_RDONLY
pwULexp O_WRONLY
pwULexp O_RDWR
pwULexp O_APPEND
pwULexp O_CREAT
pwULexp O_EXCL
pwULexp O_TRUNC

when DW:
  macro uLexp(i; header: string = "<fcntl.h>") =
    ## POSIX/Windows `importc` and export
    ## add prefix underline when `importc` under Windows
    let
      strv = i.strVal
      cn = '_' & strv
      cnn = newLit cn
    result = quote do:
      let `i`*{.importc: `cnn`, header: `header`.}: cint

  uLexp O_BINARY
  uLexp O_NOINHERIT
  uLexp O_SHORT_LIVED
  pwULexp O_TEMPORARY
  pwULexp O_RANDOM
  pwULexp O_SEQUENTIAL
  pwULexp O_TEXT
elif defined(unix):
  # no underline: `importc: "O_*"`
  pwULexp O_DSYNC
  pwULexp O_RSYNC
  pwULexp O_SYNC
  pwULexp O_NDELAY
  pwULexp O_NONBLOCK
  pwULexp O_NOCTTY
  pwULexp O_CLOEXEC

when defined(macosx):
  pwULexp O_EVTONLY
  pwULexp O_FSYNC
  pwULexp O_SYMLINK
  pwULexp O_NOFOLLOW_ANY

template `|`*(a,b: cint): cint = a or b
template `|=`*(a,b: cint) = a = a or b

