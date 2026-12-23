// O repositório de pacotes da página, visto da máquina como um servidor HTTP.
// O endereço só existe dentro dela: quem busca o arquivo é a página, na própria
// origem e com a senha que o navegador já tem. Nada passa pelo relay.
export const SERVIDOR = "pacotes.wasm-linux";
export const ENDERECO = "203.0.113.80"; // faixa reservada para documentação
const pasta = new URL("./apk/", import.meta.url);
const ARQUIVO = /^\/(wasm32\/[A-Za-z0-9_.+~-]+\.(?:apk|adb))$/;

async function lerPedido(readable) {
  const leitor = readable.getReader();
  const decodificador = new TextDecoder("latin1");
  let texto = "";
  while (!texto.includes("\r\n\r\n") && texto.length < 16384) {
    const { value, done } = await leitor.read();
    if (done) break;
    texto += decodificador.decode(value, { stream: true });
  }
  const [metodo, caminho] = texto.split("\r\n", 1)[0].split(" ");
  return { leitor, metodo, caminho };
}

export async function servirPacotes(sessao) {
  const { leitor, metodo, caminho } = await lerPedido(sessao.readable);
  const nome = ARQUIVO.exec(caminho ?? "")?.[1];
  let situacao = "404 Not Found";
  let corpo = new Uint8Array();
  if (nome && metodo === "GET") {
    const resposta = await fetch(new URL(encodeURI(nome), pasta), { signal: sessao.signal });
    if (resposta.ok) {
      corpo = new Uint8Array(await resposta.arrayBuffer());
      situacao = "200 OK";
    }
  }
  const saida = sessao.writable.getWriter();
  await saida.write(new TextEncoder().encode(
    `HTTP/1.1 ${situacao}\r\nContent-Length: ${corpo.length}\r\nConnection: close\r\n\r\n`,
  ));
  if (corpo.length) await saida.write(corpo);
  await saida.close();
  // Espera a máquina fechar o lado dela.
  while (!(await leitor.read()).done);
}

// Ensina a máquina a usar o repositório, também em discos criados antes dele.
// Quem comentar a linha com # não a recebe de volta.
export async function ligarPacotes(linux) {
  const resposta = await fetch(new URL("chave.rsa.pub", pasta));
  if (!resposta.ok) return;
  const roteiro = `
    chave=/etc/apk/keys/wasm-linux.rsa.pub lista=/etc/apk/repositories
    mkdir -p /etc/apk/keys
    [ "$(cat $chave 2>/dev/null)" = "$1" ] || printf '%s\\n' "$1" > $chave
    grep -qF "$2" $lista 2>/dev/null || echo "$2" >> $lista`;
  const indice = `http://${SERVIDOR}/wasm32/Packages.adb`;
  await linux.run(["sh", "-c", roteiro, "sh", (await resposta.text()).trim(), indice]);
}
