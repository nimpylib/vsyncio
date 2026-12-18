## On non-js, this pkg simply export std/syncio, unless `-d:vio`
import ./vsyncio/private/conditions
when defined(js) or useVIO or defined(nimdoc):
  import ./vsyncio/fileimpl as fileobj
  export fileobj except getBlkSize,
         initBufAsPy, pushCharBack, flush, endOfFileMayErr,
         isatty, # not exported to keep consist with std/syncio
         IOBase,
         RawIOBase, FileIO,
         newNodenoFileIO, newNativeFileIO, newVirtFileIO,
         BufferedIOBase, BufferedWriter, BufferedReader,
         BufferedRWPair, BufferedRandom
else:
  import std/syncio
  export syncio

