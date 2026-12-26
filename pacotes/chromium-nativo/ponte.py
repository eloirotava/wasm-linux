#!/usr/bin/env python3
"""Recebe as opções que o GN do Chromium passaria a um clang para Linux e chama
o compilador da nossa máquina, sem as que só existem no clang do Google.
uso: ponte.py cc|c++ OPÇÕES"""
import os
import sys

modo, args = sys.argv[1], sys.argv[2:]
compila = "-c" in args or "-E" in args or "-S" in args
fora_inicio = (
    "--sysroot", "--target=", "-fuse-ld", "-fcrash-diagnostics", "-fsanitize",
    "-fno-sanitize", "-fstack-protector", "-fno-lifetime-dse", "-fPIC", "-fPIE",
    "-fpic", "-fpie", "-flto", "-fsplit-lto", "-fwhole-program", "-fno-split-lto",
    "-fdiagnostics-show-inlining", "-fextend-variable-liveness", "-fstrict-flex",
    "-gsplit", "-ggnu", "-gsimple", "-m64", "-m32", "-msse", "-march", "-mcpu",
    "-fcf-protection", "-fno-auto-", "-ffile-compilation", "-fwasm-exceptions",
    "-fcomplete-member", "-W", "-fno-math-errno-", "-no-canonical", "-ftrivial-auto",
    "-fstack-clash", "-fmodules", "-fmodule", "-pie", "-rdynamic", "-static-", "-latomic", "-luuid",
)
sai, i = [], 0
while i < len(args):
    a = args[i]
    if a in ("-mllvm", "-Xclang", "-s"):
        i += 2
        continue
    if a.startswith("-s") and a[2:3].isupper():  # opções do Emscripten
        i += 1
        continue
    if a.startswith("-Wl,") and not compila:
        if "--export" in a or "whole-archive" in a:
            sai.append(a)
    elif a.startswith("-Wa,") or a.startswith("-Wp,"):
        pass
    elif not a.startswith(fora_inicio):
        sai.append(a)
    i += 1

if compila:
    sai += ["-w", "-Qunused-arguments", "-fno-pic", "-matomics", "-mbulk-memory", "-mtail-call"]
else:
    sai += [os.environ["MMAP_ZINHO"], os.environ["FIM_DE_THREAD"], "-Wl,--table-base=1024", "-Wl,--error-limit=0"]
compilador = os.environ["MAQ_CC" if modo == "cc" else "MAQ_CXX"]
os.execvp(compilador, [compilador, *sai])
