// O lado da página do relay.js: opções de rede para createNetwork().
import { ENDERECO, SERVIDOR, servirPacotes } from "./pacotes.js";

const base = new URL("./rede/", import.meta.url);

export async function temRelay() {
  try {
    const resposta = await fetch(new URL("estado", base));
    return resposta.ok && (await resposta.json()).relay === true;
  } catch {
    return false;
  }
}

async function resolveDns(nome) {
  if (nome.toLowerCase() === SERVIDOR) return [ENDERECO];
  const url = new URL("dns", base);
  url.searchParams.set("nome", nome);
  const resposta = await fetch(url);
  return resposta.ok ? resposta.json() : [];
}

async function connectTcp(sessao) {
  if (sessao.target.hostname === ENDERECO) return servirPacotes(sessao);
  const url = new URL("tcp", base);
  url.protocol = url.protocol === "https:" ? "wss:" : "ws:";
  url.searchParams.set("ip", sessao.target.hostname);
  url.searchParams.set("porta", sessao.target.port);
  const ws = new WebSocket(url);
  ws.binaryType = "arraybuffer";
  const fechar = () => ws.close();
  sessao.signal.addEventListener("abort", fechar, { once: true });
  try {
    let entrada;
    const recebidos = new ReadableStream({ start: (c) => void (entrada = c) });
    // Só lê da máquina depois do "ok": até lá ela vê a conexão pendente, e uma
    // recusa do destino chega a ela como recusa.
    await new Promise((ok, falha) => {
      let terminou = false;
      ws.onmessage = ({ data }) => {
        if (data === "ok") return ok();
        if (terminou) return;
        if (data === "fim") {
          terminou = true;
          return entrada.close();
        }
        entrada.enqueue(new Uint8Array(data));
      };
      ws.onclose = () => {
        const erro = new Error("conexão encerrada pelo relay");
        falha(erro);
        if (!terminou) entrada.error(erro);
        terminou = true;
      };
    });
    await Promise.all([
      sessao.readable.pipeTo(
        new WritableStream({
          async write(dados) {
            // WebSocket não avisa quando esvazia.
            while (ws.bufferedAmount > 1024 * 1024 && ws.readyState === WebSocket.OPEN) {
              await new Promise((ok) => setTimeout(ok, 20));
            }
            ws.send(dados);
          },
          close: () => ws.send("fim"),
        }),
      ),
      (async () => {
        const saida = sessao.writable.getWriter();
        const leitor = recebidos.getReader();
        for (;;) {
          const { value, done } = await leitor.read();
          if (done) break;
          await saida.write(value);
          if (ws.readyState === WebSocket.OPEN) ws.send(`+${value.byteLength}`);
        }
        await saida.close();
      })(),
    ]);
  } finally {
    sessao.signal.removeEventListener("abort", fechar);
    ws.close();
  }
}

// Um WebSocket por par (porta da máquina, destino), uma mensagem por datagrama.
// UDP pode perder pacotes: o que não cabe na fila é descartado.
const fluxos = new Map();

function sendUdp({ source, target, payload, reply }) {
  const chave = `${source.hostname}:${source.port}>${target.hostname}:${target.port}`;
  let fluxo = fluxos.get(chave);
  if (!fluxo) {
    const url = new URL("udp", base);
    url.protocol = url.protocol === "https:" ? "wss:" : "ws:";
    url.searchParams.set("ip", target.hostname);
    url.searchParams.set("porta", target.port);
    const ws = new WebSocket(url);
    ws.binaryType = "arraybuffer";
    fluxo = { ws, fila: [] };
    fluxos.set(chave, fluxo);
    ws.onopen = () => {
      for (const dados of fluxo.fila) ws.send(dados);
      fluxo.fila = [];
    };
    ws.onmessage = ({ data }) => fluxo.reply(new Uint8Array(data));
    // Destino recusado: guarda a recusa um pouco, para não insistir a cada pacote.
    ws.onclose = () => setTimeout(() => fluxos.delete(chave), 1000);
  }
  fluxo.reply = reply;
  const { ws, fila } = fluxo;
  if (ws.readyState === WebSocket.CONNECTING) {
    if (fila.length < 64) fila.push(payload);
  } else if (ws.readyState === WebSocket.OPEN && ws.bufferedAmount < 256 * 1024) {
    ws.send(payload);
  }
}

export const relay = { connectTcp, resolveDns, sendUdp };
