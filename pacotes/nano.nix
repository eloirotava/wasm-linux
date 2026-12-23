{ pkgs, stdenv, ncurses }:

stdenv.mkDerivation {
  pname = "nano";
  version = "9.4";
  src = pkgs.fetchurl {
    url = "https://www.nano-editor.org/dist/v9/nano-9.4.tar.xz";
    sha256 = "f3b688f50d7458cd6cfcea1200a8dad7405fe92da7036200eb7ecf42480c99be";
  };
  nativeBuildInputs = [ pkgs.pkg-config ];
  buildInputs = [ ncurses ];

  # Não há fork() em wasm. O nano só o usa para chamar outros programas (corretor
  # ortográfico, formatador, ^T) e já avisa quando a chamada falha.
  postPatch = ''
    for arquivo in src/files.c src/text.c; do
      substituteInPlace $arquivo --replace-fail "fork()" "((pid_t)-1)"
    done
  '';

  configureFlags = [
    "--enable-utf8"
    "--disable-nls"
    "--disable-libmagic"
    "--sysconfdir=/etc"
  ];

  # As cores: sem isto o nano abre tudo em preto e branco.
  postInstall = ''
    mkdir -p $out/etc
    dados=$(cd $out && find . -type d -name nano -path '*share*' | head -1 | cut -c2-)
    test -f "$out$dados/c.nanorc"
    echo "include $dados/*.nanorc" > $out/etc/nanorc
  '';

  passthru.apk.depends = [ "ncurses" ];
}
