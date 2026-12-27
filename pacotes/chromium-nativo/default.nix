# O ambiente para compilar o Chromium por etapas. Como no Firefox, a árvore é
# grande demais para uma compilação do Nix que recomeça do zero a cada erro.
{ pkgs, stdenv, mmap, rust-toolchain, x11 }:
let
  # __cxa_thread_atexit_impl(), que a musl não tem; a mesma do Firefox.
  fim-de-thread = stdenv.mkDerivation {
    name = "fim-de-thread";
    dontUnpack = true;
    buildPhase = ''
      $CXX -O2 -include stdint.h -x c++ -c ${../firefox-navegador/fim_de_thread.inc} -o fim.o
      $CC -O2 -I${./compat/include} -c ${./compat/fork.c} -o fork.o
      $AR rcs libfim.a fim.o fork.o
    '';
    installPhase = "install -Dm644 libfim.a $out/lib/libfim.a";
  };
in
stdenv.mkDerivation {
  name = "chromium-ambiente";
  nativeBuildInputs = [ pkgs.binaryen ];
  NIX_CFLAGS_COMPILE = "-I${mmap}/include -I${./compat/include} -idirafter ${x11.libxcb}/include";
  # A janela: o Chromium fala com o X11 pela libxcb.
  X11_LIGAR = "-L${x11.libxcb}/lib -L${x11.libxau}/lib -L${x11.libxdmcp}/lib -lxcb -lXau -lXdmcp";
  MMAP_ZINHO = "${mmap}/lib/libmmapzinho.a";
  FIM_DE_THREAD = "${fim-de-thread}/lib/libfim.a";
  RUST_COMPILADOR = rust-toolchain.toolchain;
  RUST_SYSROOT = rust-toolchain.sysroot;
  maxMemory = 4 * 1024 * 1024 * 1024;
  dontUnpack = true;
  installPhase = "touch $out";
}
