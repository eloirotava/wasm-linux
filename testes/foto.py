# Monta um PNG com os retângulos que o Xvfb da máquina mandou (formato em
# pacotes/x11/pagina.c). uso: foto.py tela.gz foto.png
import struct
import sys
import zlib

d = zlib.decompressobj(31).decompress(open(sys.argv[1], "rb").read())
i = n = L = A = 0
tela = None
while i + 8 <= len(d):
    x, y, w, h = struct.unpack_from("<4H", d, i)
    i += 8
    if i + w * h * 4 > len(d):
        break
    if tela is None:  # o primeiro é a tela inteira
        L, A = x + w, y + h
        tela = bytearray(b"\0\0\0\xff" * (L * A))
    for k in range(h):
        if y + k < A and x + w <= L:
            o = ((y + k) * L + x) * 4
            tela[o : o + w * 4] = d[i + k * w * 4 : i + (k + 1) * w * 4]
    i += w * h * 4
    n += 1
print(f"foto: {len(d)} bytes, {n} retângulos, {L}x{A}")
if tela:
    c = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
    linhas = b"".join(b"\0" + tela[k * L * 4 : (k + 1) * L * 4] for k in range(A))
    open(sys.argv[2], "wb").write(b"\x89PNG\r\n\x1a\n" + c(b"IHDR", struct.pack(">2I5B", L, A, 8, 6, 0, 0, 0))
                                  + c(b"IDAT", zlib.compress(linhas)) + c(b"IEND", b""))
