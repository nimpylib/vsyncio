## Raw (unbuffered) binary IO, mirroring Python's `io.RawIOBase` and `io.FileIO`.
##
## `FileIO` is the concrete raw file. A `seekable` file does positioned
## reads/writes (so the buffered layer can track the position itself); the
## standard streams are non-seekable and are read/written sequentially.

const Js = defined(js)
import pkg/handy_sugars/trans_imp
import ./rawio/[base, fileio, virt]
export base, virt
when Js:
  impExpCwd rawio, [nodeno]
else:
  impExpCwd rawio, [native]
export fileio except filePos, posIsSet

