
import pkg/handy_sugars/assumes
import ./private/utils
import ../iobase
export iobase

type
  RawIOBase* = ref object of IOBase
    writable*: bool

using f: RawIOBase
method initBufAsPy*(f; buf: int) =
  raise newException(ValueError, "cannot setbuf for raw IO")
method pushCharBack*(f; c: char) =
  raise newException(IOError, "cannot ungetc for raw IO on JS backend")

RawIOBase.genReadWriteTypedArrayX read, base, unreachable
RawIOBase.genReadWriteTypedArrayX write, base, unreachable
genReadWriteTypedArray read, buf: f.read(buf, 0, buf.len)
genReadWriteTypedArray write, buf: f.write(buf, 0, buf.len)

