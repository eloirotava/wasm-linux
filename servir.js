#!/usr/bin/env node
// Serve a página com os cabeçalhos que SharedArrayBuffer exige.
// Também liga o relay de rede.
// uso: node servir.js [pasta] [porta]   (só em 127.0.0.1)
const http = require("node:http");
const fs = require("node:fs");
const path = require("node:path");
const relay = require("./relay.js");

const raiz = path.resolve(process.argv[2] ?? "site");
const porta = Number(process.argv[3] ?? 8080);
const tipos = {
  ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8", ".json": "application/json", ".wasm": "application/wasm",
};

const servidor = http.createServer((req, res) => {
  if (req.url.startsWith("/rede/")) {
    return relay.responder(req, res).catch(() => res.writeHead(400).end());
  }
  let nome;
  try {
    nome = decodeURIComponent(new URL(req.url, "http://x").pathname);
  } catch {
    return res.writeHead(400).end();
  }
  const arquivo = path.join(raiz, nome.endsWith("/") ? nome + "index.html" : nome);
  if (!arquivo.startsWith(raiz + path.sep)) return res.writeHead(403).end();
  fs.stat(arquivo, (erro, info) => {
    if (erro || !info.isFile()) return res.writeHead(404).end();
    res.writeHead(200, {
      "Content-Type": tipos[path.extname(arquivo)] ?? "application/octet-stream",
      "Content-Length": info.size,
      "Cross-Origin-Opener-Policy": "same-origin",
      "Cross-Origin-Embedder-Policy": "require-corp",
      "Cache-Control": "no-cache",
    });
    fs.createReadStream(arquivo).pipe(res);
  });
});
// A página do Firefox procura o relay na própria pasta.
servidor.on("upgrade", (req) => (req.url = req.url.replace(/^\/firefox(?=\/rede\/)/, "")));
relay.ligar(servidor);
servidor.listen(porta, "127.0.0.1", () => console.log(`http://127.0.0.1:${porta}/`));
