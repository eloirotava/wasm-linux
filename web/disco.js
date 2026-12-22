// O disco persistente: um arquivo ext4 no armazenamento do navegador (OPFS).
function ligarWorker() {
  const worker = new Worker(new URL("./disco-worker.js", import.meta.url), { type: "module" });
  const pendentes = new Map();
  let proximo = 0;
  worker.onmessage = ({ data: { id, valor, erro } }) => {
    const { ok, falha } = pendentes.get(id);
    pendentes.delete(id);
    if (erro) falha(Object.assign(new Error(erro.mensagem), { name: erro.nome }));
    else ok(valor);
  };
  worker.onerror = (evento) => {
    for (const { falha } of pendentes.values()) falha(new Error(evento.message || "worker do disco"));
    pendentes.clear();
  };
  const pedir = (operacao, dados = {}) =>
    new Promise((ok, falha) => {
      pendentes.set(proximo, { ok, falha });
      worker.postMessage({ id: proximo++, operacao, ...dados });
    });
  return { pedir, encerrar: () => worker.terminate() };
}

// Devolve um BlockStorage do lowland. `data` é a própria memória da máquina,
// compartilhada com o worker: nada é copiado no caminho.
export async function abrirDisco(imagem) {
  const { pedir, encerrar } = ligarWorker();
  try {
    const { capacidade, criado } = await pedir("abrir", { imagem });
    return {
      criado,
      armazenamento: {
        capacity: capacidade,
        read: (em, dados) => pedir("ler", { em, dados }),
        write: (em, dados) => pedir("escrever", { em, dados }),
        flush: () => pedir("descarregar"),
        async close() {
          await pedir("fechar");
          encerrar();
        },
      },
    };
  } catch (erro) {
    encerrar();
    throw erro;
  }
}

// As três abaixo exigem a máquina desligada.
export async function copiaDoDisco() {
  const pasta = await navigator.storage.getDirectory();
  const arquivo = await (await pasta.getFileHandle("disco.ext4")).getFile();
  return new Response(arquivo.stream().pipeThrough(new CompressionStream("gzip"))).blob();
}

export async function restaurarDisco(arquivo) {
  const { pedir, encerrar } = ligarWorker();
  try {
    await pedir("restaurar", { arquivo });
  } finally {
    encerrar();
  }
}

export async function apagarDisco() {
  await (await navigator.storage.getDirectory()).removeEntry("disco.ext4");
}
