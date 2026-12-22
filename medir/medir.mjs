// node medir.mjs NOME URL — cronometra a mesma carga numa máquina dentro do Chrome.
// A página expõe window.terminal com a interface do xterm.js.
import { spawn } from "node:child_process";
import { appendFileSync, writeFileSync } from "node:fs";
const [nome, url] = process.argv.slice(2);
const LIMITE = 120000;
const PY = (n, e) => `python3 -c 's=0
for i in range(${n}): s+=${e}
print(s)'`;
const USO = [
  ["awk, 1 milhão de somas, sem %", "awk 'BEGIN{for(i=0;i<1000000;i++)s+=i*0.5;print s}'"],
  ["awk, 1 milhão de voltas, com %", "awk 'BEGIN{for(i=0;i<1000000;i++)s+=i%7;print s}'"],
  ["abrir o python", "python3 -c 'print(1)'"],
  ["python, 1 milhão de somas inteiras", PY(1000000, "i%7")],
  ["python, 1 milhão de contas com vírgula", PY(1000000, "i*0.5")],
];
const CARGA = {
  v86: [
    ["(preparo)", "mkdir -p /m; mount -t iso9660 /dev/sda /m; ls /m | wc -l"],
    ["apk add python3 (arquivos locais)", "apk add --no-network --allow-untrusted --force-non-repository /m/*.apk >/tmp/l; tail -1 /tmp/l; python3 -V"],
    ...USO,
    ["C, 20 milhões de contas, x87", "/m/x87"],
    ["C, 20 milhões de contas, SSE2", "/m/sse2"],
  ],
  lowland: [["apk add python3 (pela rede)", "apk add python3 | tail -1"], ...USO],
}[nome];
const zz = (ms) => new Promise((r) => setTimeout(r, ms));
const chrome = spawn("google-chrome", ["--headless=new", "--no-sandbox", "--disable-gpu",
  "--user-data-dir=/tmp/perfil", "--remote-debugging-port=9377", "about:blank"], { stdio: "ignore" });
let alvo;
for (let i = 0; i < 60 && !alvo; i++) {
  await zz(500);
  try { alvo = (await (await fetch("http://127.0.0.1:9377/json")).json()).find((x) => x.type === "page"); } catch {}
}
const ws = new WebSocket(alvo.webSocketDebuggerUrl);
await new Promise((r) => (ws.onopen = r));
let id = 0;
const espera = new Map();
ws.onmessage = ({ data }) => {
  const d = JSON.parse(data);
  if (d.id) espera.get(d.id)(d.result);
  else if (d.method === "Runtime.exceptionThrown") console.log("EXC", JSON.stringify(d.params.exceptionDetails).slice(0, 400));
  else if (d.method === "Log.entryAdded") console.log("LOG", d.params.entry.text.slice(0, 200), d.params.entry.url ?? "");
};
const cmd = (method, params = {}) => new Promise((r) => { espera.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
const js = async (e) => (await cmd("Runtime.evaluate", { expression: e, returnByValue: true }))?.result?.value;
const tela = async () => (await js(`(()=>{const b=window.terminal?.buffer?.active;if(!b)return"";let s="";for(let i=0;i<b.length;i++)s+=b.getLine(i).translateToString(true)+"\\n";return s.trimEnd()})()`)) ?? "";
const ate = async (re, limite = LIMITE) => {
  const t0 = performance.now();
  while (!re.test(await tela())) {
    if (performance.now() - t0 > limite) return null;
    await zz(50);
  }
  return (performance.now() - t0) / 1000;
};
const digita = (s) => js(`(()=>{const t=window.terminal,s=${JSON.stringify(s)};t.input?t.input(s):t._core.coreService.triggerDataEvent(s,true)})()`);
const linhas = [];
const anota = (o, s) => { linhas.push(`| ${nome} | ${o} | ${s === null ? "não terminou" : s.toFixed(2) + " s"} |`); console.log(linhas.at(-1)); };
await cmd("Runtime.enable"); await cmd("Log.enable"); await cmd("Page.enable");
await cmd("Page.navigate", { url });
const partida = await ate(/[#$]$/, 240000);
anota("até o shell", partida);
if (partida !== null) {
  await zz(1000);
  for (const [i, [o, c]] of CARGA.entries()) {
    await digita(`${c.replaceAll("\n", "\r")}; echo f''im${i} rc=$?\r`);
    const s = await ate(new RegExp(`^fim${i} rc=`, "m"));
    const ok = new RegExp(`^fim${i} rc=0`, "m").test(await tela());
    anota(ok ? o : `${o} (FALHOU)`, s);
    if (s === null || !ok) break;
  }
}
console.log(await tela());
writeFileSync("resultado.md", linhas.join("\n") + "\n");
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, "| máquina | carga | tempo |\n|---|---|---|\n" + linhas.join("\n") + "\n");
chrome.kill("SIGKILL");
process.exit(partida === null ? 1 : 0);
