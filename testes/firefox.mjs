// Abre o Firefox em wasm, navega, digita na barra de endereço e confere o
// perfil depois de recarregar. Uso: node firefox.mjs URL [segundos]; fotos em ./fotos.
import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
const [url, segundos = 240] = process.argv.slice(2);
const PORTA = 9379;
mkdirSync("fotos", { recursive: true });
const navegador = spawn(process.env.NAVEGADOR ?? "google-chrome", [
  "--headless=new", "--no-sandbox", "--disable-dev-shm-usage",
  "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist",
  `--user-data-dir=${mkdtempSync(tmpdir() + "/firefox-")}`,
  `--remote-debugging-port=${PORTA}`, "about:blank",
], { stdio: "ignore", detached: true });
const sair = (codigo) => {
  try { process.kill(-navegador.pid, "SIGKILL"); } catch {}
  process.exit(codigo);
};
const esperar = (ms) => new Promise((ok) => setTimeout(ok, ms));
let alvo;
for (let i = 0; i < 60 && !alvo; i++) {
  await esperar(500);
  try {
    alvo = (await (await fetch(`http://127.0.0.1:${PORTA}/json`)).json()).find((x) => x.type === "page");
  } catch {}
}
const ws = new WebSocket(alvo.webSocketDebuggerUrl);
await new Promise((ok) => (ws.onopen = ok));
const respostas = new Map();
const registro = [];
const pedidos = [];
let id = 0;
ws.onmessage = ({ data }) => {
  const d = JSON.parse(data);
  if (d.id) return respostas.get(d.id)?.(d.result);
  if (d.method === "Runtime.exceptionThrown") {
    registro.push("EXC " + JSON.stringify(d.params.exceptionDetails).slice(0, 900));
  } else if (d.method === "Network.requestWillBeSent") {
    pedidos.push(d.params.request.url);
  } else if (d.method === "Runtime.consoleAPICalled") {
    registro.push(d.params.args.map((a) => a.value ?? a.description).join(" ").slice(0, 400));
  }
};
const cmd = (method, params = {}) =>
  new Promise((ok) => {
    respostas.set(++id, ok);
    ws.send(JSON.stringify({ id, method, params }));
  });
const js = async (expression) =>
  (await cmd("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true }))?.result?.value;
const firefox = (codigo) => js(`gecko.evalChrome(${JSON.stringify(codigo)})`);
const foto = async (nome) =>
  writeFileSync(`fotos/${nome}.png`, Buffer.from((await cmd("Page.captureScreenshot")).data, "base64"));
const inicio = Date.now();
const dizer = (...texto) => console.log(((Date.now() - inicio) / 1000).toFixed(1) + "s", ...texto);
const reprovar = async (motivo) => {
  dizer("FALHOU", motivo, "| estado:", await Promise.race([js("document.getElementById('estado').textContent"), esperar(3000)]));
  console.log(registro.slice(0, 40).concat("…", registro.slice(-60)).join("\n"));
  await Promise.race([foto("falhou"), esperar(5000)]);
  sair(1);
};
setTimeout(() => reprovar("tempo esgotado"), segundos * 1000);
const ate = async (oque, teste, limite = 60) => {
  const fim = Date.now() + limite * 1000;
  while (!(await teste())) {
    if (Date.now() > fim) await reprovar(oque);
    await esperar(300);
  }
  dizer("OK", oque);
};
const tecla = async (key, code = key, modifiers = 0, text) => {
  const t = { key, code, modifiers, windowsVirtualKeyCode: key === "Enter" ? 13 : key.toUpperCase().charCodeAt(0) };
  await cmd("Input.dispatchKeyEvent", { type: "keyDown", ...t, text });
  await cmd("Input.dispatchKeyEvent", { type: "keyUp", ...t });
  await esperar(40);
};
const abrirFirefox = async () => {
  await cmd("Page.navigate", { url });
  await ate("baixado", () => js("!!document.getElementById('abrir') && !document.getElementById('abrir').disabled"));
  await js("document.getElementById('abrir').click()");
  await ate("Firefox aberto", () => js("!!window.gecko"), 120);
};
const ir = (endereco) => firefox(`openTrustedLinkIn(${JSON.stringify(endereco)}, 'current'); 'ok'`);
const titulo = () => firefox("gBrowser.selectedBrowser.contentTitle + ' | ' + gBrowser.currentURI.spec");

await cmd("Runtime.enable");
await cmd("Page.enable");
await cmd("Network.enable");
await cmd("Emulation.setDeviceMetricsOverride", { width: 1200, height: 760, deviceScaleFactor: 1, mobile: false });
await abrirFirefox();
await foto("1-aberto");
await ir("https://example.com/");
await ate("site HTTPS", async () => (await titulo())?.includes("Example Domain"));

// Pela barra de endereço, com teclado de verdade.
await tecla("l", "KeyL", 2);
await esperar(500);
for (const letra of "pt.wikipedia.org/wiki/WebAssembly") {
  await tecla(letra, /[a-z]/i.test(letra) ? "Key" + letra.toUpperCase() : letra === "." ? "Period" : "Slash",
    /[A-Z]/.test(letra) ? 8 : 0, letra);
}
await foto("2-digitado");
await tecla("Enter", "Enter", 0, "\r");
await ate("Wikipédia digitada", async () => /WebAssembly.*wikipedia/i.test(await titulo()));
await esperar(3000);
await foto("3-wikipedia");

// Página que só existe se o JavaScript dela rodar.
await ir("https://todomvc.com/examples/react/dist/");
await ate("aplicativo em React", async () => /React/i.test(await titulo()));
await esperar(4000);
await foto("4-react");

// O que se baixa lá dentro tem de chegar inteiro ao navegador de fora.
const pasta = mkdtempSync(tmpdir() + "/baixados-");
await cmd("Browser.setDownloadBehavior", { behavior: "allow", downloadPath: pasta });
await ir("https://deb.debian.org/debian/pool/main/b/busybox/busybox_1.35.0.orig.tar.bz2");
const arquivo = pasta + "/busybox_1.35.0.orig.tar.bz2";
await ate("download no navegador de fora", async () => existsSync(arquivo));
await foto("5-download");
const soma = createHash("sha256").update(readFileSync(arquivo)).digest("hex");
if (soma !== "faeeb244c35a348a334f4a59e44626ee870fb07b6884d68c10ae8bc19f83a694") await reprovar("download corrompido");
dizer("OK conteúdo do download");

await firefox(`Services.prefs.setStringPref('teste.perfil', 'ficou');
  PlacesUtils.bookmarks.insert({ parentGuid: PlacesUtils.bookmarks.toolbarGuid, url: 'https://example.com/', title: 'teste' })
    .then(() => { window.favoritoGravado = true; }); 'ok'`);
await ate("favorito gravado", async () => (await firefox("String(!!window.favoritoGravado)")) === "true");
const cookies = () => firefox("String(Services.cookies.cookies.filter(c => c.host.includes('wikipedia') && !c.isSession).length)");
dizer("cookies da Wikipédia:", await cookies());
if (!(await cookies() > 0)) await reprovar("a Wikipédia não deixou cookie para testar");
await esperar(8000);
const grandes = () => pedidos.filter((u) => /gecko\.wasm|interface\.tar/.test(u)).length;
if (grandes() !== 2) await reprovar(`esperava 2 arquivos grandes na primeira vez, vieram ${grandes()}`);
pedidos.length = 0;
await abrirFirefox();
if (grandes()) await reprovar("baixou de novo os arquivos grandes");
dizer("OK segunda vez sem baixar os arquivos grandes");
await ate("perfil depois de recarregar", async () => (await firefox("Services.prefs.getStringPref('teste.perfil', '')")) === "ficou", 5);
await ate("cookies depois de recarregar", async () => (await cookies()) > 0, 10);
await firefox(`PlacesUtils.bookmarks.fetch({ url: 'https://example.com/' })
  .then((f) => { window.favorito = f?.title; }); 'ok'`);
await ate("favorito depois de recarregar", async () => (await firefox("String(window.favorito)")) === "teste", 10);
dizer("memória da página:", await js("performance.measureUserAgentSpecificMemory().then(m => Math.round(m.bytes / 1e6) + ' MB')"));
const excecoes = registro.filter((linha) => linha.startsWith("EXC"));
console.log([...new Set(excecoes)].slice(0, 5).join("\n"));
console.log("PASSOU");
sair(0);
