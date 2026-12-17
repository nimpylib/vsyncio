
import ../../private/conditions
template genImpl(imported; name; nameDef) {.dirty.} =
  bind useVIO
  when defined(js) or useVIO:
    import imported as nio
    export name
  else:
    nameDef

template gen*(name; nameDef) {.dirty.} =
  bind genImpl
  genImpl(../../fileimpl, name, nameDef)

template genBase*(name; nameDef) {.dirty.} =
  bind genImpl
  genImpl(../../fileimpl/iobase, name, nameDef)
