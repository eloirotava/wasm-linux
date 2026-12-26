# O ambiente para compilar o Chromium por etapas. Como no Firefox, a árvore é
# grande demais para uma compilação do Nix que recomeça do zero a cada erro.
{ pkgs, stdenv, mmap }:
stdenv.mkDerivation {
  name = "chromium-ambiente";
  nativeBuildInputs = [ pkgs.binaryen ];
  NIX_CFLAGS_COMPILE = "-I${mmap}/include";
  MMAP_ZINHO = "${mmap}/lib/libmmapzinho.a";
  maxMemory = 4 * 1024 * 1024 * 1024;
  dontUnpack = true;
  installPhase = "touch $out";
}
