
import ./private/utils
genBase truncate:
  import ../extra/truncate
  proc truncate*(f: File; size = f.getFilePos()): int64{.discardable.} =
    result = size
    ftruncate(f.getOsFileHandle().int, size)

