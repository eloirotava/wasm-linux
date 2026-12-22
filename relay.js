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
// WS  /rede/wisp/             várias conexões TCP num WebSocket só, no protocolo
//     Wisp v1 (github.com/MercuryWorkshop/wisp-protocol). É o que o Firefox usa.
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
const MAX_FLUXOS = 256; // conexões TCP dentro de um WebSocket Wisp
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
const NOME = /^[a-z0-9_.-]{1,253}$/i;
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

const WISP = { CONNECT: 1, DATA: 2, CONTINUE: 3, CLOSE: 4 };
const WISP_PACOTES = 128; // quantos DATA o cliente pode mandar sem novo CONTINUE

function conectarWisp(ws) {
  const fluxos = new Map();
  let cheio = false;
  const enviar = (tipo, id, corpo, feito) => {
    if (ws.readyState !== ws.OPEN) return;
    const pacote = Buffer.allocUnsafe(5 + corpo.length);
    pacote.writeUInt8(tipo, 0);
    pacote.writeUInt32LE(id, 1);
    corpo.copy(pacote, 5);
    ws.send(pacote, feito);
  };
  const continuar = (id) => {
    const corpo = Buffer.allocUnsafe(4);
    corpo.writeUInt32LE(WISP_PACOTES);
    enviar(WISP.CONTINUE, id, corpo);
  };
  const encerrar = (id, motivo) => {
    if (fluxos.delete(id)) enviar(WISP.CLOSE, id, Buffer.from([motivo]));
  };
  // O protocolo não confirma o que a página recebeu: segura todos os fluxos
  // enquanto o WebSocket tiver dados demais por mandar.
  const esvaziou = () => {
    if (!cheio || ws.bufferedAmount > JANELA / 2) return;
    cheio = false;
    for (const { tcp } of fluxos.values()) tcp?.resume();
  };

  async function abrir(id, nome, porta) {
    const fluxo = { tcp: null, fila: [], recebidos: 0 };
    fluxos.set(id, fluxo);
    const ips = net.isIPv4(nome) ? [nome] : await resolve4(nome).catch(() => []);
    if (fluxos.get(id) !== fluxo) return;
    if (!ips.length) return encerrar(id, 0x42);
    const ip = ips.find(permitido);
    if (!ip) return encerrar(id, 0x48);

    const tcp = (fluxo.tcp = net.connect({ host: ip, port: porta }));
    const limite = setTimeout(() => tcp.destroy(), 15000);
    tcp.on("connect", () => clearTimeout(limite));
    tcp.on("data", (dados) => {
      if (fluxos.get(id) !== fluxo) return;
      enviar(WISP.DATA, id, dados, esvaziou);
      if (ws.bufferedAmount > JANELA) cheio = true;
      if (cheio) tcp.pause();
    });
    tcp.on("drain", () => ws.resume());
    tcp.on("error", () => {});
    tcp.on("close", (erro) => {
      clearTimeout(limite);
      ws.resume();
      if (fluxos.get(id) === fluxo) encerrar(id, erro ? 0x03 : 0x02);
    });
    for (const dados of fluxo.fila) tcp.write(dados);
    fluxo.fila = [];
  }

  ws.on("message", (dados, binario) => {
    if (!binario || dados.length < 5) return ws.close(1008);
    const id = dados.readUInt32LE(1);
    const corpo = dados.subarray(5);
    const fluxo = fluxos.get(id);
    switch (dados[0]) {
      case WISP.CONNECT: {
        if (id === 0 || fluxo || corpo.length < 4) return ws.close(1008);
        const porta = corpo.readUInt16LE(1);
        const nome = corpo.toString("utf8", 3);
        const recusar = (motivo) => enviar(WISP.CLOSE, id, Buffer.from([motivo]));
        if (corpo[0] !== 1) return recusar(0x48);
        if (!porta || !NOME.test(nome)) return recusar(0x41);
        if (fluxos.size >= MAX_FLUXOS) return recusar(0x49);
        return void abrir(id, nome, porta);
      }
      case WISP.DATA:
        if (!fluxo) return; // já fechado deste lado
        if (++fluxo.recebidos % (WISP_PACOTES / 2) === 0) continuar(id);
        if (!fluxo.tcp) return void fluxo.fila.push(corpo);
        if (fluxo.tcp.writable && !fluxo.tcp.write(corpo) && fluxo.tcp.writableLength > JANELA) {
          ws.pause();
        }
        return;
      case WISP.CLOSE:
        fluxos.delete(id);
        fluxo?.tcp?.end();
        fluxo?.tcp?.resume();
        fluxo?.tcp?.setTimeout(30000, () => fluxo.tcp.destroy());
    }
  });
  manterVivo(ws);
  ws.on("error", () => {});
  ws.on("close", () => {
    for (const { tcp } of fluxos.values()) tcp?.destroy();
    fluxos.clear();
  });
  continuar(0);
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
  if (!NOME.test(nome)) return json(400, null);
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
    if (url.pathname === "/rede/wisp/") {
      if (!mesmaOrigem(req)) return recusar("403 Forbidden");
      if (wss.clients.size >= MAX_CONEXOES) return recusar("503 Service Unavailable");
      return wss.handleUpgrade(req, socket, cabeca, conectarWisp);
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
