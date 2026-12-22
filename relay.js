#!/usr/bin/env node
// A saída de rede da máquina: DNS por HTTP e uma conexão TCP por WebSocket.
//   node relay.js [porta]          sozinho, atrás de um proxy com senha
//   require("./relay.js").ligar()  dentro do servir.js
//
// GET /rede/estado            {"relay":true}
// GET /rede/dns?nome=x        ["1.2.3.4", ...]
// WS  /rede/tcp?ip=x&porta=n  o relay manda "ok" quando conecta. Dados vão em
//     mensagens binárias, "fim" encerra um sentido, e a página confirma com
//     "+n" os bytes que a máquina já aceitou.
// WS  /rede/udp?ip=x&porta=n  uma mensagem binária por datagrama.
//
// UDP só sai para os destinos de RELAY_UDP, separados por vírgula, no formato
// ip:porta ou *:porta. O padrão, *:7844, é o Cloudflare Tunnel.
//
// Quem alcança o relay sai para a internet pelo IP dele: não o exponha sem
// senha. Destinos que não são da internet pública são recusados.
const http = require("node:http");
const net = require("node:net");
const dgram = require("node:dgram");
const { resolve4 } = require("node:dns/promises");
const { WebSocketServer } = require("ws");

const JANELA = 1024 * 1024; // bytes à espera de confirmação da página
const MAX_CONEXOES = 128;
const UDP_PARADO = 180000; // ms sem tráfego até soltar a porta
const DESTINOS_UDP = new Set((process.env.RELAY_UDP ?? "*:7844").split(",").map((d) => d.trim()));

const internos = new net.BlockList();
for (const rede of [
  "0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8", "169.254.0.0/16",
  "172.16.0.0/12", "192.0.0.0/24", "192.0.2.0/24", "192.168.0.0/16", "198.18.0.0/15",
  "198.51.100.0/24", "203.0.113.0/24", "224.0.0.0/4", "240.0.0.0/4",
]) {
  const [ip, bits] = rede.split("/");
  internos.addSubnet(ip, Number(bits));
}
const permitido = (ip) => net.isIPv4(ip) && !internos.check(ip);

// Outro site aberto no mesmo navegador levaria a senha guardada junto.
function mesmaOrigem(req) {
  try {
    return new URL(req.headers.origin).host === req.headers.host;
  } catch {
    return false;
  }
}

const udpPermitido = (ip, porta) =>
  DESTINOS_UDP.has(`*:${porta}`) || DESTINOS_UDP.has(`${ip}:${porta}`);

// A Cloudflare derruba WebSocket parado por 100 s.
function manterVivo(ws) {
  let vivo = true;
  const pulso = setInterval(() => {
    if (!vivo) return ws.terminate();
    vivo = false;
    ws.ping();
  }, 40000);
  ws.on("pong", () => (vivo = true));
  ws.on("close", () => clearInterval(pulso));
}

function conectarUdp(ws, ip, porta) {
  const udp = dgram.createSocket("udp4");
  let conectado = false;
  let fila = [];
  const parado = setTimeout(() => ws.close(1000), UDP_PARADO);
  // Conectado, o kernel só entrega o que vem desse destino.
  udp.connect(porta, ip, () => {
    conectado = true;
    for (const dados of fila) udp.send(dados, () => {});
    fila = [];
  });
  udp.on("message", (dados) => {
    parado.refresh();
    if (ws.bufferedAmount < JANELA) ws.send(dados);
  });
  udp.on("error", () => {});
  ws.on("message", (dados, binario) => {
    if (!binario) return ws.close(1008);
    parado.refresh();
    if (conectado) udp.send(dados, () => {});
    else if (fila.length < 64) fila.push(dados);
  });
  manterVivo(ws);
  ws.on("error", () => {});
  ws.on("close", () => {
    clearTimeout(parado);
    udp.close();
  });
}

function conectar(ws, ip, porta) {
  const tcp = net.connect({ host: ip, port: porta, allowHalfOpen: true });
  let pendentes = 0;
  const limite = setTimeout(() => tcp.destroy(new Error("tempo esgotado")), 15000);
  manterVivo(ws);

  tcp.on("connect", () => {
    clearTimeout(limite);
    ws.send("ok");
  });
  tcp.on("data", (dados) => {
    ws.send(dados);
    pendentes += dados.length;
    if (pendentes >= JANELA) tcp.pause();
  });
  tcp.on("end", () => ws.readyState === ws.OPEN && ws.send("fim"));
  tcp.on("error", () => ws.close(4001, "falha na conexao"));
  tcp.on("close", () => ws.close());
  tcp.on("drain", () => ws.resume());

  ws.on("message", (dados, binario) => {
    if (binario) {
      if (tcp.writable && !tcp.write(dados)) ws.pause();
      return;
    }
    const texto = dados.toString();
    if (texto === "fim") return tcp.end();
    const lidos = /^\+(\d{1,9})$/.exec(texto);
    if (!lidos) return ws.close(1008);
    pendentes -= Number(lidos[1]);
    if (pendentes < JANELA) tcp.resume();
  });
  ws.on("error", () => {});
  ws.on("close", () => {
    clearTimeout(limite);
    tcp.destroy();
  });
}

async function responder(req, res) {
  const url = new URL(req.url, "http://x");
  const json = (codigo, valor) =>
    res
      .writeHead(codigo, { "Content-Type": "application/json", "Cache-Control": "no-store" })
      .end(JSON.stringify(valor));
  if (url.pathname === "/rede/estado") return json(200, { relay: true });
  if (url.pathname !== "/rede/dns") return json(404, null);
  const nome = url.searchParams.get("nome") ?? "";
  if (!/^[a-z0-9_.-]{1,253}$/i.test(nome)) return json(400, null);
  json(200, (await resolve4(nome).catch(() => [])).filter(permitido));
}

function ligar(servidor) {
  const wss = new WebSocketServer({
    noServer: true, maxPayload: 1024 * 1024, perMessageDeflate: false,
  });
  servidor.on("upgrade", (req, socket, cabeca) => {
    const recusar = (motivo) => socket.end(`HTTP/1.1 ${motivo}\r\nConnection: close\r\n\r\n`);
    socket.on("error", () => {});
    let url;
    try {
      url = new URL(req.url, "http://x");
    } catch {
      return recusar("400 Bad Request");
    }
    const ip = url.searchParams.get("ip") ?? "";
    const porta = Number(url.searchParams.get("porta"));
    const udp = url.pathname === "/rede/udp";
    if (!udp && url.pathname !== "/rede/tcp") return recusar("404 Not Found");
    if (!Number.isInteger(porta) || porta < 1 || porta > 65535) return recusar("400 Bad Request");
    if (!mesmaOrigem(req) || !permitido(ip)) return recusar("403 Forbidden");
    if (udp && !udpPermitido(ip, porta)) return recusar("403 Forbidden");
    if (wss.clients.size >= MAX_CONEXOES) return recusar("503 Service Unavailable");
    wss.handleUpgrade(req, socket, cabeca, (ws) => (udp ? conectarUdp : conectar)(ws, ip, porta));
  });
}

module.exports = { ligar, responder };

if (require.main === module) {
  const porta = Number(process.argv[2] ?? 8100);
  const servidor = http.createServer((req, res) => {
    responder(req, res).catch(() => res.writeHead(400).end());
  });
  ligar(servidor);
  servidor.listen(porta, "127.0.0.1", () => console.log(`relay em 127.0.0.1:${porta}`));
}
