type CanIOOpenT = int|string

import pkg/pyerrors/oserr

when defined(js):
  import ../fileimpl/private/helpers
  proc ftruncateImpl(file: Positive; length: Natural) =
    catchJsErrAndRaise fsFtruncateSync(file.cint, length.cint)
  proc truncateImpl(file: CanIOOpenT; length: Natural) =
    when file is int:
      ftruncateImpl file, length
    else:
      catchJsErrAndRaise fsTruncateSync(file.cstring, length.cint)

else:
  #import ./open_close
  const DW = defined(windows)
  when DW:
    import ../privte/O_consts
    # errno_t _chsize_s(int _FileHandle, __int64 _Size);
    proc chsize_s(fd: cint, size: int64): cint{.importc:"_chsize_s", header:"<io.h>".}
    
    {.header: "<io.h>".}
    proc open(f: cstring, flag: cint): cint {.importc: "_open".}
    proc close(fd: cint): cint {.importc: "_close", discardable.}
    {.pop.}
  else:
    import std/posix

  template ftruncateImplAux(file: Positive, length: int64): cint =
    when DW:
      chsize_s(file.cint, length)
    else:
      posix.ftruncate(file.cint, length.Off)

  proc ftruncateImpl(file: Positive, length: int64) =
      let err = ftruncateImplAux(file, length)
      if err.int != 0:
        raiseErrno err

  proc truncateImpl(file: CanIOOpenT, length: Natural) =
    when file is int:
      ftruncateImpl file, length
    else:
      when DW:
        let fd = open(file, O_WRONLY | O_BINARY | O_NOINHERIT)
        defer: close(fd)
        ftruncateImpl(fd, length)
      else:
        let err = truncate(cstring file, Off length)
        if 0 != err:
          raiseErrnoWithPath file, err

proc ftruncate*(file: Positive, length: Natural) =
  #sys.audit("os.truncate", file, length)
  ftruncateImpl(file, length)

proc truncate*(file: CanIOOpenT, length: Natural) =
  #sys.audit("os.truncate", file, length)
  truncateImpl(file, length)

