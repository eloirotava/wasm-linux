#!/usr/bin/env python3
"""PROVISÓRIO, até as peças virem com cppgc_enable_object_section_gcinfo=false.
Tira a marca "não descartar" dos cppgc::GCInfo, para o ligador jogar fora os que
ninguém usa: são 166 mil, e o índice deles só vai até 16383.
uso: soltar_tipos.py ARQUIVO..."""
import mmap
import re
import sys

NOME = rb"_ZN5cppgc8internal11GCInfoTraitI"
# tipo 1 (dado), sinais com NO_STRIP (0x80) em dois bytes, tamanho, nome
SIMBOLO = re.compile(rb"\x01([\x80-\xff])\x01(?=([\x00-\x7f]|[\x80-\xff][\x00-\x7f])" + NOME + rb")", re.S)
SEGMENTO = re.compile(rb"[\x80-\xff]{0,4}[\x00-\x7f]\x00\x10")
total = arquivos = 0
for caminho in sys.argv[1:]:
    with open(caminho, "r+b") as f:
        try:
            m = mmap.mmap(f.fileno(), 0)
        except ValueError:
            continue
        n = 0
        for x in SIMBOLO.finditer(m):
            t = x.group(2)
            tam = t[0] if len(t) == 1 else (t[0] & 127) | t[1] << 7
            fim = x.end() + len(t) + tam
            # Na tabela de símbolos vêm depois segmento, posição 0 e tamanho 16. O
            # nome também aparece na lista de COMDATs, que não pode ser mexida.
            if m[fim - 9 : fim] == b"7gc_infoE" and SEGMENTO.match(m, fim):
                n += 1
                m[x.end() - 1] = 0  # mesmo tamanho: o byte alto vira zero
        total += n
        arquivos += n > 0
        m.close()
print(f"tipos soltos: {total} em {arquivos} arquivos")
