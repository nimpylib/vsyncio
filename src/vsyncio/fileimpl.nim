## re-declares `File`/`FileHandle` and implements file IO
## on top of `node:fs` or Deno's synchronous FsFile API when JS,
## modeled after `std/syncio`.

import pkg/handy_sugars/trans_imp

impExpCwd fileimpl, [
  iobase, rawio, bufferedio, stdios, openfile,
]

