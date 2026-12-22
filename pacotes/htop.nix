{ pkgs, stdenv, ncurses }:

stdenv.mkDerivation {
  pname = "htop";
  version = "3.5.3";
  src = pkgs.fetchurl {
    url = "https://github.com/htop-dev/htop/releases/download/3.5.3/htop-3.5.3.tar.xz";
    sha256 = "a8b164386494cb85bb255a415a3f5f80afe7a0c4491da5d113b3a0f951087e65";
  };
  buildInputs = [ ncurses ];

  # Não há fork() em wasm. Ele só serve para chamar strace, lsof, rc-status e
  # systemctl, que não existem aqui; o htop já trata a falha.
  postPatch = ''
    for arquivo in TraceScreen.c OpenFilesScreen.c linux/OpenRCMeter.c linux/SystemdMeter.c; do
      substituteInPlace $arquivo --replace-fail "fork()" "((pid_t)-1)"
    done
  '';

  configureFlags = [
    "--enable-static" # sem dlopen
    "--enable-unicode"
    "--disable-hwloc"
    "--disable-delayacct"
    "--disable-capabilities"
    "--disable-sensors"
    "--disable-unwind"
  ];

  passthru.apk.depends = [ "ncurses" ];
}
