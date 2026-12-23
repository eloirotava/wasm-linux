#!/usr/bin/env python3
"""Isola bibliotecas estáticas de wasm, como se cada grupo fosse uma .so.
Uso: isolar.py DESTINO CAIRO_RENAME_H --donas a.a b.a --todas a.a b.a c.a ...

O Firefox e o GTK trazem cada um a sua cairo, pixman, png e expat. Num executável
só os nomes colidem. Aqui tudo o que as bibliotecas "donas" definem ganha o
prefixo gtk__, nelas e em todas as que as usam. Fica de fora o que o Firefox já
renomeia do lado dele: ali o nome comum quer dizer mesmo a cairo do GTK.
"""
import pathlib
import sys

PREFIXO = b"gtk__"


class Leitor:
    def __init__(self, dados, pos=0):
        self.d, self.p = dados, pos

    def leb(self):
        r = s = 0
        while True:
            b = self.d[self.p]
            self.p += 1
            r |= (b & 127) << s
            s += 7
            if not b & 128:
                return r

    def bytes(self, n):
        self.p += n
        return self.d[self.p - n : self.p]

    def nome(self):
        return self.bytes(self.leb())


def leb(n):
    s = bytearray()
    while True:
        b, n = n & 127, n >> 7
        s.append(b | (128 if n else 0))
        if not n:
            return bytes(s)


def nome(b):
    return leb(len(b)) + b


def limites(r):
    f = r.leb()
    r.leb()
    if f & 1:
        r.leb()


def importacoes(corpo, troca):
    r = Leitor(corpo)
    n = r.leb()
    s = bytearray(leb(n))
    for _ in range(n):
        modulo, campo, ini = r.nome(), r.nome(), r.p
        tipo = r.bytes(1)[0]
        if tipo == 0:
            r.leb()
        elif tipo == 1:
            r.bytes(1)
            limites(r)
        elif tipo == 2:
            limites(r)
        elif tipo == 3:
            r.bytes(2)
        elif tipo == 4:
            r.bytes(1)
            r.leb()
        else:
            raise ValueError(f"importação de tipo {tipo}")
        s += nome(modulo) + nome(troca.get(campo, campo)) + corpo[ini : r.p]
    return bytes(s)


def simbolos(corpo, troca, definidos):
    """Reescreve a tabela de símbolos; anota em definidos os globais daqui."""
    r = Leitor(corpo)
    n = r.leb()
    s = bytearray(leb(n))
    for _ in range(n):
        tipo = r.bytes(1)[0]
        flags = r.leb()
        s += bytes([tipo]) + leb(flags)
        indefinido, local, explicito = flags & 0x10, flags & 2, flags & 0x40
        if tipo == 3:
            s += leb(r.leb())
            continue
        if tipo != 1:
            s += leb(r.leb())
        if tipo == 1 or not indefinido or explicito:
            texto = r.nome()
            if not indefinido and not local:
                definidos.add(texto)
            s += nome(texto if local else troca.get(texto, texto))
        if tipo == 1 and not indefinido:
            s += leb(r.leb()) + leb(r.leb()) + leb(r.leb())
    assert r.p == len(corpo)
    return bytes(s)


def grupos(corpo, troca):
    """Grupos do C++ (COMDAT): o vinculador descarta os de mesmo nome."""
    r = Leitor(corpo)
    n = r.leb()
    s = bytearray(leb(n))
    for _ in range(n):
        g = r.nome()
        s += nome(troca.get(g, g)) + leb(r.leb())
        k = r.leb()
        s += leb(k)
        for _ in range(k):
            s += r.bytes(1) + leb(r.leb())
    assert r.p == len(corpo)
    return bytes(s)


def objeto(dados, troca, definidos):
    if dados[:4] != b"\0asm":
        return dados
    r, s = Leitor(dados, 8), bytearray(dados[:8])
    while r.p < len(dados):
        id_ = r.bytes(1)[0]
        corpo = r.bytes(r.leb())
        if id_ == 2:
            corpo = importacoes(corpo, troca)
        elif id_ == 0:
            c = Leitor(corpo)
            if c.nome() == b"linking":
                novo = bytearray(corpo[: c.p]) + leb(c.leb())
                while c.p < len(corpo):
                    sub = c.bytes(1)[0]
                    parte = c.bytes(c.leb())
                    if sub == 8:
                        parte = simbolos(parte, troca, definidos)
                    elif sub == 7:
                        parte = grupos(parte, troca)
                    novo += bytes([sub]) + leb(len(parte)) + parte
                corpo = bytes(novo)
        s += bytes([id_]) + leb(len(corpo)) + corpo
    return bytes(s)


def arquivo(dados, troca, definidos):
    """Percorre um .a do formato GNU. O índice sai: o llvm-ranlib refaz."""
    assert dados[:8] == b"!<arch>\n", "não é um .a comum"
    p, s = 8, bytearray(dados[:8])
    while p < len(dados):
        cab = dados[p : p + 60]
        tam = int(cab[48:58])
        corpo = dados[p + 60 : p + 60 + tam]
        p += 60 + tam + (tam & 1)
        rotulo = cab[:16].rstrip()
        if rotulo in (b"/", b"/SYM64/"):
            continue
        if rotulo != b"//":
            corpo = objeto(corpo, troca, definidos)
        s += cab[:48] + str(len(corpo)).encode().ljust(10) + cab[58:60] + corpo
        if len(corpo) & 1:
            s += b"\n"
    return bytes(s)


def principal(args):
    destino = pathlib.Path(args[0])
    corte = args.index("--todas")
    livres = {l.split()[1].encode() for l in open(args[1]) if l.startswith("#define cairo")}
    donas, todas = args[args.index("--donas") + 1 : corte], args[corte + 1 :]
    nomes = set()
    for a in donas:
        arquivo(pathlib.Path(a).read_bytes(), {}, nomes)
    troca = {n: PREFIXO + n for n in nomes - livres}
    destino.mkdir(parents=True, exist_ok=True)
    for a in todas:
        (destino / pathlib.Path(a).name).write_bytes(arquivo(pathlib.Path(a).read_bytes(), troca, set()))
    print(f"isolar: {len(nomes)} nomes em {len(donas)} bibliotecas; {len(todas)} reescritas")


if __name__ == "__main__":
    principal(sys.argv[1:])
