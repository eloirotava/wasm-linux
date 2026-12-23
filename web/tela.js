// Área de trabalho: o Xvfb da máquina manda por stdout os retângulos que mudaram
// e recebe mouse e teclado por stdin (formato em pacotes/x11/pagina.c).

const [MOVE, APERTA, SOLTA, TECLA_DESCE, TECLA_SOBE] = [1, 2, 3, 4, 5];

// KeyboardEvent.code -> código evdev, por posição na tabela.
const TECLAS = new Map();
const faixa = (inicio, nomes) =>
  nomes.split(" ").forEach((nome, i) => nome !== "-" && TECLAS.set(nome, inicio + i));
faixa(1, "Escape Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal Backspace Tab");
faixa(16, "KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight Enter ControlLeft");
faixa(30, "KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Backquote ShiftLeft Backslash");
faixa(44, "KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash ShiftRight NumpadMultiply AltLeft Space CapsLock");
faixa(59, "F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 NumLock ScrollLock Numpad7 Numpad8 Numpad9 NumpadSubtract");
faixa(75, "Numpad4 Numpad5 Numpad6 NumpadAdd Numpad1 Numpad2 Numpad3 Numpad0 NumpadDecimal - - IntlBackslash F11 F12 IntlRo");
faixa(96, "NumpadEnter ControlRight NumpadDivide PrintScreen AltRight - Home ArrowUp PageUp ArrowLeft ArrowRight End ArrowDown PageDown Insert Delete");
faixa(117, "NumpadEqual - Pause - NumpadComma");
faixa(125, "MetaLeft MetaRight ContextMenu");

/** A hora local do navegador no formato POSIX, sem depender de tabela de fusos: "<-03>3". */
export function fuso() {
  const minutos = new Date().getTimezoneOffset();
  const par = (n) => String(n).padStart(2, "0");
  const horas = Math.floor(Math.abs(minutos) / 60), resto = Math.abs(minutos) % 60;
  const nome = `${minutos > 0 ? "-" : "+"}${par(horas)}${resto ? par(resto) : ""}`;
  return `<${nome}>${minutos < 0 ? "-" : ""}${horas}${resto ? ":" + par(resto) : ""}`;
}

/** Põe o `startx` na máquina; devolve um fluxo que recebe algo a cada pedido dele. */
export async function ouvirStartx(linux) {
  const programa = await (await fetch(new URL("startx", import.meta.url))).arrayBuffer();
  await linux.run(
    ["sh", "-c", "cat >/bin/startx && chmod 755 /bin/startx; mkdir -p /run; rm -f /run/startx /run/tela-ligada; mkfifo /run/startx"],
    { input: new Uint8Array(programa) },
  );
  return (await linux.spawn(["sh", "-c", "while :; do cat /run/startx; done"])).stdout;
}

/** Instala na máquina o pacote gráfico, se for outro ou se faltar. */
async function instalar(linux, url, estado) {
  const versao = (await (await fetch(url + ".versao", { cache: "no-cache" })).text()).trim();
  const atual = await linux.run(["cat", "/usr/share/x11-versao"]);
  if (new TextDecoder().decode(atual.stdout).trim() === versao) return;
  estado("instalando a área de trabalho…");
  const resposta = await fetch(url);
  if (!resposta.ok) throw new Error(`pacote gráfico: HTTP ${resposta.status}`);
  const { status, stderr } = await linux.run(
    ["sh", "-c", 'tar -xzf - -C / && echo "$1" > /usr/share/x11-versao', "sh", versao],
    { input: new Uint8Array(await resposta.arrayBuffer()) },
  );
  if (!status.success) throw new Error("pacote gráfico: " + new TextDecoder().decode(stderr));
}

/** Lê exatamente n bytes por vez de um ReadableStream. */
function leitor(fluxo) {
  const origem = fluxo.getReader();
  let resto = new Uint8Array(0);
  return async (n) => {
    const saida = new Uint8Array(n);
    let cheio = 0;
    while (cheio < n) {
      if (!resto.length) {
        const { done, value } = await origem.read();
        if (done) return null;
        resto = value;
      }
      const parte = resto.subarray(0, n - cheio);
      saida.set(parte, cheio);
      cheio += parte.length;
      resto = resto.subarray(parte.length);
    }
    return saida;
  };
}

/** Liga a área de trabalho em `canvas`; resolve quando ela termina. */
export async function abrirTela(linux, canvas, estado, url) {
  await instalar(linux, url, estado);
  estado("ligando a área de trabalho…");
  const largura = Math.max(640, Math.floor(canvas.parentElement.clientWidth)) & ~1;
  const altura = Math.max(400, Math.floor(canvas.parentElement.clientHeight)) & ~1;
  canvas.width = largura;
  canvas.height = altura;
  const quadro = canvas.getContext("2d", { alpha: false });

  const x = await linux.spawn(["/bin/area-de-trabalho", `${largura}x${altura}`], {
    cwd: "/root",
    env: { HOME: "/root", PATH: "/usr/sbin:/usr/bin:/sbin:/bin", TZ: fuso() },
  });
  const entrada = x.stdin.getWriter();
  const enviar = (tipo, detalhe = 0, px = 0, py = 0) =>
    void entrada
      .write(new Uint8Array([tipo, detalhe, px, px >> 8, py, py >> 8, 0, 0]))
      .catch(() => {});

  const controle = new AbortController();
  const ouvir = (alvo, evento, acao, opcoes) =>
    alvo.addEventListener(evento, acao, { signal: controle.signal, ...opcoes });

  // No máximo um movimento por quadro, sempre antes do clique que vem depois.
  let pendente;
  const mover = () => {
    if (pendente) enviar(MOVE, 0, ...pendente);
    pendente = undefined;
  };
  const posicao = (e) => {
    const r = canvas.getBoundingClientRect();
    const limitar = (v, max) => Math.min(max - 1, Math.max(0, Math.round(v)));
    return [
      limitar(((e.clientX - r.left) * largura) / r.width, largura),
      limitar(((e.clientY - r.top) * altura) / r.height, altura),
    ];
  };
  ouvir(canvas, "pointermove", (e) => {
    if (!pendente) requestAnimationFrame(mover);
    pendente = posicao(e);
  });
  for (const [evento, tipo] of [["pointerdown", APERTA], ["pointerup", SOLTA]]) {
    ouvir(canvas, evento, (e) => {
      e.preventDefault();
      canvas.focus();
      if (tipo === APERTA) canvas.setPointerCapture(e.pointerId);
      pendente = posicao(e);
      mover();
      enviar(tipo, e.button + 1);
    });
  }
  ouvir(canvas, "contextmenu", (e) => e.preventDefault());
  ouvir(canvas, "wheel", (e) => {
    e.preventDefault();
    const botao = e.deltaY < 0 ? 4 : 5;
    enviar(APERTA, botao);
    enviar(SOLTA, botao);
  }, { passive: false });

  const apertadas = new Set();
  const tecla = (e) => {
    const codigo = TECLAS.get(e.code);
    if (!codigo) return;
    e.preventDefault();
    // Quem repete a tecla segurada é o servidor X.
    if (e.repeat) return;
    if (e.type === "keydown") apertadas.add(codigo);
    else apertadas.delete(codigo);
    enviar(e.type === "keydown" ? TECLA_DESCE : TECLA_SOBE, codigo + 8);
  };
  ouvir(canvas, "keydown", tecla);
  ouvir(canvas, "keyup", tecla);
  ouvir(canvas, "blur", () => {
    for (const codigo of apertadas) enviar(TECLA_SOBE, codigo + 8);
    apertadas.clear();
  });

  // O que o servidor escreve em stderr é o único registro de uma falha.
  let registro = "";
  void x.stderr
    .pipeThrough(new TextDecoderStream())
    .pipeTo(new WritableStream({ write: (t) => void (registro = (registro + t).slice(-20000)) }))
    .catch(() => {});

  const ler = leitor(x.stdout);
  try {
    let quadros = 0;
    for (;;) {
      const cabecalho = await ler(8);
      if (!cabecalho) break;
      const [px, py, w, h] = new Uint16Array(cabecalho.buffer);
      const pixels = await ler(w * h * 4);
      if (!pixels) break;
      quadro.putImageData(new ImageData(new Uint8ClampedArray(pixels.buffer), w, h), px, py);
      if (!quadros++) {
        estado("área de trabalho ligada");
        canvas.focus();
      }
      canvas.dataset.quadros = quadros;
    }
  } finally {
    controle.abort();
  }
  console.info(registro);
  return registro;
}
