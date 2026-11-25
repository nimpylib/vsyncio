
import pkg/jsbuiltins/[jstypedarrays, jsarraybuffer]
import ../../private/macros
export jstypedarrays, jsarraybuffer, macros
template genReadWriteTypedArrayX*(T: typedesc; read; pra; body) {.dirty.} =
  {.hint[XCannotRaiseY]: off.}
  method read*(f: T; buf: TypedArray[uint8, auto]; offset, len: int
               ): int {.pra, raises: [IOError], expBufInArr.} = body
