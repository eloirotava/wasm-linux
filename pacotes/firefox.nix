# O Firefox em wasm da Puter (github.com/HeyPuter/firefox-wasm, MPL-2.0), como
# foi publicado. Roda na página, ao lado da máquina, e não dentro dela.
{
  fetchurl,
  runCommand,
  zstd,
}:

let
  versao = "0.0.1";
  baixar =
    nome: sha256:
    fetchurl {
      url = "https://github.com/HeyPuter/firefox-wasm/releases/download/v${versao}/${nome}-v${versao}.tar.gz";
      inherit sha256;
    };
  biblioteca = baixar "gecko.js" "bac28056a00ef6e5fb4345117e73d3629e75aca00dac71389fabbce39c018a73";
  demo = baixar "chrome-demo" "c6fd1c2101722f12cc5a933ec405af8a20c6d0ae849c66a5f1703b6d26db8e8b";
in
runCommand "firefox-wasm-${versao}" { nativeBuildInputs = [ zstd ]; } ''
  mkdir -p $out interface
  tar -xzf ${biblioteca}
  tar -xzf ${demo}
  cp gecko.js/dist/gecko.wasm.zst $out/
  cp ${../web/firefox/index.html} $out/index.html

  # Sem isto a rede não volta depois que o WebSocket do relay cai uma vez.
  substitute gecko.js/dist/gecko.js $out/gecko.js --replace-fail \
    'conn.streams.clear();\n    });\n    ws.addEventListener(\"error\"' \
    'conn.streams.clear();\n      if (WISP.conn === conn) WISP.conn = null;\n    });\n    ws.addEventListener(\"error\"'

  # A interface do Firefox, em ustar com gzip: o navegador abre sem biblioteca.
  zstd -dc dist/chrome-assets.tar.zst | tar -x -C interface
  tar -C interface --format=ustar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -c . | gzip -9 -n > $out/interface.tar.gz
  cat $out/gecko.wasm.zst $out/interface.tar.gz | sha256sum | cut -c1-16 > $out/versao
''
