## Raw (unbuffered) binary IO, mirroring Python's `io.RawIOBase` and `io.FileIO`.
##
## `FileIO` is the concrete raw file. A `seekable` file does positioned
## reads/writes (so the buffered layer can track the position itself); the
## standard streams are non-seekable and are read/written sequentially.

import ./rawio/[base, fileio, nodeno, virt]
export base, nodeno, virt
export fileio except shallowFileHandle, filePos, posIsSet

