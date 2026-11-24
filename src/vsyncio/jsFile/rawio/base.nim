
import ../iobase
type
  RawIOBase* = ref object of IOBase
    writable*: bool
