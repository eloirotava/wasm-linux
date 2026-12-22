// Conversa Wisp com o relay: um site abre, a rede interna é recusada.
// Uso: node wisp.mjs http://127.0.0.1:8080/
import { createHash } from "node:crypto";
import WebSocket from "ws";
const origem = new URL(process.argv[2]);
const ws = new WebSocket(new URL("rede/wisp/", origem).href.replace("http", "ws"), { origin: origem.origin });
const conferir = (certo, oque) => {
  console.log(certo ? "OK" : "FALHOU", oque);
  if (!certo) process.exit(1);
};
setTimeout(() => conferir(false, "tempo esgotado"), 45000).unref();
const fluxos = new Map();
let pronto;
const inicio = new Promise((ok) => (pronto = ok));
ws.on("error", (e) => conferir(false, e.message));
ws.on("message", (m) => {
  const id = m.readUInt32LE(1);
  if (m[0] === 3 && id === 0) return pronto(m.readUInt32LE(5));
  const f = fluxos.get(id);
  if (m[0] === 2) f.dados.push(m.subarray(5));
  if (m[0] === 4) f.fim({ motivo: m[5], dados: Buffer.concat(f.dados) });
});
const mandar = (tipo, id, corpo) => {
  const c = Buffer.alloc(5);
  c[0] = tipo;
  c.writeUInt32LE(id, 1);
  ws.send(Buffer.concat([c, corpo]));
};
let proximo = 1;
const pedir = (nome, porta, texto = "", tipo = 1) =>
  new Promise((fim) => {
    const id = proximo++;
    fluxos.set(id, { dados: [], fim });
    const c = Buffer.alloc(3);
    c[0] = tipo;
    c.writeUInt16LE(porta, 1);
    mandar(1, id, Buffer.concat([c, Buffer.from(nome)]));
    if (texto) mandar(2, id, Buffer.from(texto));
  });
conferir((await inicio) > 0, "CONTINUE inicial");
const http = (nome, caminho) => `GET ${caminho} HTTP/1.0\r\nHost: ${nome}\r\n\r\n`;
const grande = "/debian/pool/main/b/busybox/busybox_1.35.0.orig.tar.bz2";
const [site, arquivo, ...recusados] = await Promise.all([
  pedir("example.com", 80, http("example.com", "/")),
  pedir("deb.debian.org", 80, http("deb.debian.org", grande)),
  pedir("127.0.0.1", 80), pedir("192.168.0.1", 80), pedir("10.8.0.1", 80), pedir("localhost", 80),
]);
conferir(site.dados.includes("Example Domain"), "example.com");
const corpo = arquivo.dados.subarray(arquivo.dados.indexOf("\r\n\r\n") + 4);
conferir(createHash("sha256").update(corpo).digest("hex") ===
  "faeeb244c35a348a334f4a59e44626ee870fb07b6884d68c10ae8bc19f83a694", `arquivo de ${corpo.length} bytes`);
conferir(recusados.every((r) => !r.dados.length && [0x42, 0x48].includes(r.motivo)), "rede interna recusada");
conferir((await pedir("1.1.1.1", 53, "", 2)).motivo === 0x48, "UDP recusado");
conferir((await pedir("a b", 80)).motivo === 0x41, "nome inválido recusado");
process.exit(0);
