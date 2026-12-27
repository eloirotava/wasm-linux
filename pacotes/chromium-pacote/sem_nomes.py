# Tira a tabela de nomes de funções, que só serve para ler pilhas de erro.
# uso: sem_nomes.py entrada.wasm saida.wasm
import sys

d = open(sys.argv[1], "rb").read()
assert d[:4] == b"\0asm"


def leb(i):
    r = s = 0
    while True:
        b = d[i]
        i += 1
        r |= (b & 127) << s
        s += 7
        if b < 128:
            return r, i


with open(sys.argv[2], "wb") as f:
    f.write(d[:8])
    i = 8
    while i < len(d):
        n, j = leb(i + 1)
        fim = j + n
        nome = b""
        if d[i] == 0:
            t, k = leb(j)
            nome = d[k : k + t]
        if nome == b"name" or nome.startswith(b".debug"):
            print("fora:", nome.decode(), n)
        else:
            f.write(d[i:fim])
        i = fim
    print(len(d), "->", f.tell())
