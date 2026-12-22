// Dono do arquivo do disco. O acesso síncrono do OPFS só existe em workers e
// é exclusivo: uma segunda aba não consegue abrir o mesmo disco.
const CAPACIDADE_MINIMA = 1024 * 1024;
let acesso;

async function abrir(arquivo) {
  // Logo após recarregar, a página anterior ainda pode estar soltando o disco.
  for (let tentativa = 0; ; tentativa++) {
    try {
      return await arquivo.createSyncAccessHandle();
    } catch (erro) {
      const ocupado = ["NoModificationAllowedError", "InvalidStateError"].includes(erro.name);
      if (!ocupado || tentativa === 7) {
        throw ocupado ? new DOMException("disco em uso", "NoModificationAllowedError") : erro;
      }
      await new Promise((ok) => setTimeout(ok, 10 * 2 ** tentativa));
    }
  }
}

function escreveTudo(destino, dados, em) {
  for (let feito = 0; feito < dados.byteLength; ) {
    const n = destino.write(dados.subarray(feito), { at: em + feito });
    if (n === 0) throw new Error("sem espaço no navegador");
    feito += n;
  }
}

function ehExt4(disco) {
  const magico = new Uint8Array(2);
  return disco.read(magico, { at: 1080 }) === 2 && magico[0] === 0x53 && magico[1] === 0xef;
}

// Grava ao lado e só troca no fim: uma cópia interrompida não estraga o disco.
async function gravar(pasta, compactado) {
  const arquivo = await pasta.getFileHandle("disco.novo", { create: true });
  const novo = await abrir(arquivo);
  try {
    novo.truncate(0);
    let em = 0;
    const leitor = compactado.pipeThrough(new DecompressionStream("gzip")).getReader();
    for (;;) {
      const { value, done } = await leitor.read();
      if (done) break;
      // Trechos vazios ficam como buracos no arquivo.
      if (value.some((byte) => byte !== 0)) escreveTudo(novo, value, em);
      em += value.byteLength;
    }
    novo.truncate(em);
    if (em < CAPACIDADE_MINIMA || em % 512 !== 0 || !ehExt4(novo)) {
      throw new Error("o arquivo não é um disco ext4");
    }
    novo.flush();
  } finally {
    novo.close();
  }
  await arquivo.move("disco.ext4");
}

const operacoes = {
  async abrir({ imagem }) {
    const pasta = await navigator.storage.getDirectory();
    let arquivo;
    let criado = false;
    try {
      arquivo = await pasta.getFileHandle("disco.ext4");
    } catch (erro) {
      if (erro.name !== "NotFoundError") throw erro;
      const resposta = await fetch(imagem);
      if (!resposta.ok) throw new Error(`imagem do disco: HTTP ${resposta.status}`);
      await gravar(pasta, resposta.body);
      arquivo = await pasta.getFileHandle("disco.ext4");
      criado = true;
    }
    acesso = await abrir(arquivo);
    return { capacidade: acesso.getSize(), criado };
  },
  async restaurar({ arquivo }) {
    await gravar(await navigator.storage.getDirectory(), arquivo.stream());
  },
  ler({ em, dados }) {
    let lido = 0;
    while (lido < dados.byteLength) {
      const n = acesso.read(dados.subarray(lido), { at: em + lido });
      if (n === 0) break;
      lido += n;
    }
    return lido;
  },
  escrever({ em, dados }) {
    escreveTudo(acesso, dados, em);
    return dados.byteLength;
  },
  descarregar: () => acesso.flush(),
  fechar() {
    acesso.flush();
    acesso.close();
  },
};

addEventListener("message", async ({ data: { id, operacao, ...pedido } }) => {
  try {
    postMessage({ id, valor: await operacoes[operacao](pedido) });
  } catch (erro) {
    postMessage({ id, erro: { nome: erro.name, mensagem: erro.message } });
  }
});
