// A página num Chrome de verdade: o disco sobrevive a recarregar, a cópia
// restaura o que foi apagado, e o htop desenha a tela.
// uso: node testes/pagina.mjs URL   (NAVEGADOR=chromium para trocar o Chrome)
import { spawn } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const url = process.argv[2];
const perfil = mkdtempSync(join(tmpdir(), "caixas-"));
const navegador = spawn(process.env.NAVEGADOR ?? "google-chrome", [
  "--headless=new", "--no-sandbox", "--disable-gpu", "--disable-dev-shm-usage",
  `--user-data-dir=${perfil}`, "--remote-debugging-port=9378", "--window-size=1000,700", "about:blank",
], { stdio: "ignore", detached: true });
const sair = (codigo) => {
  try { process.kill(-navegador.pid, "SIGKILL"); } catch {}
  process.exit(codigo);
};
const dormir = (ms) => new Promise((ok) => setTimeout(ok, ms));

let pagina;
for (let i = 0; i < 60 && !pagina; i++) {
  await dormir(500);
  try {
    const abas = await (await fetch("http://127.0.0.1:9378/json")).json();
    pagina = abas.find((aba) => aba.type === "page");
  } catch {}
}
const ws = new WebSocket(pagina.webSocketDebuggerUrl);
await new Promise((ok) => (ws.onopen = ok));
let id = 0;
let excecoes = 0;
const pendentes = new Map();
ws.onmessage = ({ data }) => {
  const m = JSON.parse(data);
  if (m.id) pendentes.get(m.id)(m.result);
  else if (m.method === "Runtime.exceptionThrown") {
    excecoes++;
    console.log("exceção:", JSON.stringify(m.params.exceptionDetails).slice(0, 600));
  } else if (m.method === "Runtime.consoleAPICalled") {
    console.log("console:", m.params.args.map((a) => a.value ?? a.description).join(" ").slice(0, 400));
  } else if (m.method === "Page.javascriptDialogOpening") {
    void cdp("Page.handleJavaScriptDialog", { accept: true });
  }
};
const cdp = (method, params = {}) =>
  new Promise((ok) => {
    pendentes.set(++id, ok);
    ws.send(JSON.stringify({ id, method, params }));
  });
const js = async (expression) =>
  (await cdp("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true }))?.result?.value;
const tela = async () => (await js(`(() => {
  const b = window.terminal?.buffer.active; if (!b) return "";
  let s = ""; for (let i = 0; i < b.length; i++) s += b.getLine(i).translateToString(true) + "\\n";
  return s.trimEnd(); })()`)) ?? "";
const estado = async () => (await js(`document.getElementById("estado")?.textContent`)) ?? "";

async function espera(oque, condicao, limite = 60) {
  const inicio = Date.now();
  while (!(await condicao())) {
    if (Date.now() - inicio > limite * 1000) {
      console.log(`FALHOU: ${oque}\nestado: ${await estado()}\n${await tela()}`);
      sair(1);
    }
    await dormir(200);
  }
  console.log(`ok: ${oque} (${((Date.now() - inicio) / 1000).toFixed(1)} s)`);
}
const pronta = async () => /salvo/.test(await estado()) && /# $|#$/.test(await tela());
const digita = (texto) => js(`window.terminal.input(${JSON.stringify(texto)})`);
let ordem = 0;
async function comando(oque, linha, esperado) {
  const n = ++ordem;
  await digita(`${linha}; echo f''im${n}\r`);
  await espera(oque, async () => (await tela()).includes(`fim${n}`));
  const saida = await tela();
  if (!esperado.test(saida)) {
    console.log(`FALHOU: ${oque}, esperava ${esperado}\n${saida}`);
    sair(1);
  }
}
const recarrega = async () => {
  await js("window.antiga = true");
  await cdp("Page.reload");
  await espera("a página recarregou", async () => (await js("window.antiga")) !== true);
};

await cdp("Runtime.enable");
await cdp("Page.enable");
await cdp("Page.navigate", { url });
await espera("primeira partida, criando o disco", pronta, 120);
await comando("df mostra o disco", "df -h /", /9\d\d\.\dM|1\.0G|\d+%\s+\/\s/);
await comando("grava com sync", "echo guardado > /root/a; sync", /root@/);
await comando("cria o rc.local",
  "printf '#!/bin/sh\\necho partiu $(uname -r); date > /root/partida\\n' > /etc/rc.local; chmod +x /etc/rc.local", /root@/);
await comando("grava sem sync", "echo solto > /root/b; sleep 3", /root@/);

await recarrega();
await espera("segunda partida", pronta);
await comando("arquivos sobreviveram", "cat /root/a /root/b", /guardado\nsolto/);

await comando("o rc.local rodou sozinho", "sleep 1; ls /root/partida; cat /var/log/rc.local", /partiu 7\./);

// O repositório da página: instala o nano, escreve, salva e sai.
await comando("apk add nano", "apk update && apk add nano && nano --version", /GNU nano, version \d/);
await digita("clear; nano /root/nota.txt\r");
await espera("nano desenha", async () => /GNU nano \d/.test(await tela()) && /\^X/.test(await tela()));
await digita("feito no nano");
await espera("nano mostra o texto", async () => /feito no nano/.test(await tela()));
console.log(await tela());
await digita("\x18"); // ^X
await espera("nano pergunta se salva", async () => /Save modified buffer/.test(await tela()));
await digita("y");
await espera("nano confirma o nome", async () => /Write to File/.test(await tela()));
await digita("\r");
await espera("nano sai", async () => !/\^X/.test(await tela()));
await comando("o nano salvou", "clear; cat /root/nota.txt", /feito no nano/);

await digita("htop\r");
await espera("htop desenha", async () => /Load average/.test(await tela()) && /F10/.test(await tela()));
await dormir(2000);
console.log(await tela());
await digita("q");
await espera("htop sai", async () => !/F10/.test(await tela()));

// Cópia: baixa, apaga o arquivo, restaura a cópia e ele volta.
await js(`(() => { const criar = URL.createObjectURL.bind(URL);
  URL.createObjectURL = (b) => { window.copia = b; return criar(b); }; })()`);
await js(`document.getElementById("baixar").click()`);
await espera("cópia pronta", async () => /cópia pronta/.test(await estado()), 90);
console.log("cópia:", await js("window.copia.size"), "bytes");
await js(`(async () => { const c = await caches.open("teste");
  await c.put("/copia", new Response(window.copia)); })()`);
await recarrega();
await espera("partida após a cópia", pronta);
await comando("apaga o arquivo", "rm /root/a; sync; ls /root/a", /No such file/);
await js(`(async () => { const c = await caches.open("teste");
  const d = new DataTransfer(); d.items.add(new File([await (await c.match("/copia")).blob()], "copia.gz"));
  const e = document.getElementById("arquivo"); e.files = d.files; window.antiga = true;
  e.dispatchEvent(new Event("change")); })()`);
await espera("a página recarregou com a cópia", async () => (await js("window.antiga")) !== true, 90);
await espera("partida com a cópia", pronta);
await comando("a cópia trouxe o arquivo", "cat /root/a", /\nguardado/);

// Apagar o disco volta à imagem original.
await js(`window.antiga = true; document.getElementById("apagar").click()`);
await espera("a página recarregou sem o disco", async () => (await js("window.antiga")) !== true, 90);
await espera("partida com disco novo", pronta, 120);
await comando("disco zerado", "ls /root/a", /No such file/);
console.log(excecoes ? `FALHOU: ${excecoes} exceções na página` : "PASSOU");
sair(excecoes ? 1 : 0);
