
import pkg/jsbuiltins/denoDetect
const
  Node* = defined(nodejs)
  Deno* = defined(deno)
  Pure* = defined(jspure) or defined(jsAlert) or defined(karax)
const useVIO* = defined(vio) or Pure
template nodenoOrPure*(node, deno, pure) {.dirty.} =
  bind Node, Deno, Pure
  when Node: node
  elif Deno: deno
  elif Pure: pure
  else:
    node
    deno
    pure
template denoOrPure*(deno, pure) {.dirty.} =
  bind Deno, Pure
  when Deno: deno
  elif Pure: pure
  else:
    deno
    pure
template denoOnly*(deno) {.dirty.} =
  bind Node, Pure
  when not Node and not Pure: deno

template nodenoExpr*(node, deno): untyped =
  bind Node, Deno, inDeno
  when Node: node
  elif Deno: deno
  else:
    if inDeno: deno
    else: node

