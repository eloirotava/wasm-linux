# GTK 3 e o Mousepad, o editor do Xfce, num programa só: em wasm não há dlopen().
{
  lib,
  pkgs,
  stdenv,
  zlib,
  x11,
}:

let
  inherit (x11) autotools;

  python = pkgs.python3.withPackages (p: [
    p.packaging
    p.setuptools
  ]);

  # O Meson testa funções ligando com --start-group, que o wasm-ld recusa: todo
  # teste com mais de uma biblioteca responderia "não existe".
  programa = pkgs.meson.overrideAttrs (old: {
    postPatch = toString (old.postPatch or "") + ''
      sed -i 's/^\( *\)if isinstance(self.compiler.linker, (GnuLikeDynamicLinkerMixin.*/\1if False:/' \
        mesonbuild/compilers/mixins/clike.py
      grep -q 'if False:' mesonbuild/compilers/mixins/clike.py
    '';
    doCheck = false;
    doInstallCheck = false;
  });

  # O que não for pedido fica de fora.
  meson =
    args:
    x11.meson (
      {
        inherit programa;
        mesonAutoFeatures = "disabled";
        # Quem corrige as chamadas de tipo trocado é o --fpcast-emu, no fim.
        NIX_CFLAGS_COMPILE = "-Wno-cast-function-type-mismatch";
        CC_FOR_BUILD = "${pkgs.stdenv.cc}/bin/cc";
        # Mostra todos os erros de uma vez, em vez de parar no primeiro.
        ninjaFlags = [ "-k0" ];
      }
      // args
      // {
        ferramentas = [
          python
          pkgs.gettext
        ]
        ++ (args.ferramentas or [ ]);
      }
    );

  # glib-mkenums, glib-compile-resources e companhia, que rodam durante a compilação.
  nativas = [ pkgs.glib.dev ];
in
rec {
  inherit meson nativas;

  ffi = stdenv.mkDerivation {
    pname = "ffi-fpcast";
    version = "3.4";
    src = ./ffi;
    buildPhase = ''
      $CC -O2 -Wall -c ffi.c
      $AR rcs libffi.a ffi.o
    '';
    installPhase = ''
      install -Dm644 libffi.a $out/lib/libffi.a
      install -Dm644 ffi.h $out/include/ffi.h
      mkdir -p $out/lib/pkgconfig
      printf '%s\n' 'prefix=/' 'Name: libffi' 'Description: libffi' 'Version: 3.4' \
        'Cflags: -I''${prefix}/include' 'Libs: -L''${prefix}/lib -lffi' > $out/lib/pkgconfig/libffi.pc
    '';
  };

  pcre2 = autotools {
    nome = "pcre2";
    configureFlags = [
      "--disable-pcre2grep-callout"
      "--disable-pcre2grep-callout-fork"
      "--disable-pcre2grep-jit"
    ];
  };

  glib = meson {
    nome = "glib";
    deps = [
      zlib
      pcre2
      ffi
    ];
    patches = [ ./glib-spawn.patch ];
    postPatch = ''
      patchShebangs --build .
      # Só serve a outras linguagens, e pede uma libffi completa.
      sed -i "/^subdir('girepository')/d" meson.build
      # Sem fork(): quem chama já trata a falha.
      sed -i 's/\bfork ()/((pid_t) -1)/' glib/gbacktrace.c glib/gspawn-posix.c glib/gtestutils.c gio/gtestdbus.c
      # Sem mmap() de arquivo: lê tudo para a memória.
      sed -i 's/^#ifdef HAVE_MMAP/#if 1/' glib/gmappedfile.c
      sed -i '0,/^struct _GMappedFile/s//#include "mapa-lido.h"\nstruct _GMappedFile/' glib/gmappedfile.c
      grep -q mapa-lido.h glib/gmappedfile.c
      cp ${./mapa-lido.h} glib/mapa-lido.h
      # Os pacotes ficam em /share.
      sed -i 's#"/usr/local/share/:/usr/share/"#"/share/:/usr/share/"#' glib/gutils.c
      grep -q '"/share/:/usr/share/"' glib/gutils.c
    '';
    mesonFlags = [
      "-Dtests=false"
      "-Dxattr=false"
      "-Dnls=disabled"
      "-Dglib_debug=disabled"
      "-Dman-pages=disabled"
      "-Ddocumentation=false"
    ];
  };

  atk = meson {
    nome = "at-spi2-core";
    deps = [
      glib
      libxml2
    ];
    ferramentas = nativas;
    patches = [ ];
    mesonFlags = [
      "-Datk_only=true"
      "-Ddocs=false"
    ];
  };

  gdk-pixbuf = meson {
    nome = "gdk-pixbuf";
    deps = [
      glib
      x11.libpng
    ];
    ferramentas = nativas;
    patches = [ ];
    mesonFlags = [
      "-Dpng=enabled"
      "-Dbuiltin_loaders=all"
      "-Dgio_sniffing=false"
      "-Dman=false"
      "-Dtests=false"
      "-Dinstalled_tests=false"
    ];
  };

  fribidi = meson {
    nome = "fribidi";
    depsBuildBuild = [ pkgs.stdenv.cc ];
    postPatch = "patchShebangs --build .";
    mesonFlags = [
      "-Ddocs=false"
      "-Dtests=false"
      "-Dbin=false"
    ];
  };

  harfbuzz = meson {
    nome = "harfbuzz";
    deps = [
      glib
      x11.freetype
    ];
    ferramentas = nativas;
    postPatch = "patchShebangs --build .";
    mesonFlags = [
      "-Dglib=enabled"
      "-Dfreetype=enabled"
    ];
  };

  cairo = meson {
    nome = "cairo";
    deps = [
      glib
      zlib
      x11.libpng
      x11.pixman
      x11.fontconfig
      x11.libxext
      x11.libxrender
    ];
    patches = [ ];
    postPatch = "patchShebangs --build version.py";
    mesonFlags = [
      "-Dglib=enabled"
      "-Dzlib=enabled"
      "-Dpng=enabled"
      "-Dfreetype=enabled"
      "-Dfontconfig=enabled"
      "-Dxlib=enabled"
    ];
  };

  pango = meson {
    nome = "pango";
    deps = [
      glib
      fribidi
      harfbuzz
      cairo
    ];
    ferramentas = nativas;
    patches = [ ];
    mesonFlags = [
      "-Dfontconfig=enabled"
      "-Dfreetype=enabled"
      "-Dcairo=enabled"
      "-Dbuild-testsuite=false"
      "-Dbuild-examples=false"
      "-Ddocumentation=false"
      "-Dman-pages=false"
    ];
  };

  epoxy = meson {
    nome = "libepoxy";
    deps = [ x11.libx11 ];
    patches = [ ];
    postPatch = "patchShebangs --build src/*.py";
    mesonFlags = [
      "-Dglx=yes"
      "-Degl=no"
      "-Dx11=true"
      "-Dtests=false"
    ];
  };

  libxi = autotools {
    nome = "libxi";
    deps = [
      x11.libxext
      x11.libxfixes
    ];
    configureFlags = [
      "--enable-malloc0returnsnull"
      "--disable-docs"
      "--disable-specs"
    ];
  };

  gtk = meson {
    nome = "gtk3";
    deps = [
      glib
      atk
      gdk-pixbuf
      pango
      cairo
      epoxy
      libxi
      x11.libxrandr
      x11.libxcursor
      x11.libxcomposite
      x11.libxdamage
    ];
    ferramentas = nativas;
    patches = [ ];
    postPatch = ''
      patchShebangs --build .
      # A ponte de acessibilidade precisa do D-Bus, que não existe aqui.
      sed -i "s/^  atkbridge_dep  = dependency.*/  atkbridge_dep  = []/; /atk_pkgs += \['atk-bridge-2.0'\]/d" meson.build
      sed -i '/atk-bridge.h/d; /atk_bridge_adaptor_init/d' gtk/a11y/gtkaccessibility.c
      # Só restariam módulos carregados com dlopen(): impressoras.
      sed -i "s/^subdir('modules')/cdata.set_quoted('GTK_PRINT_BACKENDS', ''')/; /Print backends:/d" meson.build
      # As telas citam componentes pelo nome, que o GTK procuraria no executável com
      # dlsym(). Aqui ele registra todos os seus e procura entre os registrados.
      sed -i '/^_gtk_builder_resolve_type_lazily/,/^}/{/^{/,/^}/d}' gtk/gtkbuilder.c
      sed -i '/^_gtk_builder_resolve_type_lazily/a {\n  gtk_test_register_all_types ();\n  return g_type_from_name (name);\n}' gtk/gtkbuilder.c
      sed -i '0,/^#include "gtkbuilder.h"/s//&\n#include "gtktestutils.h"/' gtk/gtkbuilder.c
      grep -q 'gtktestutils.h' gtk/gtkbuilder.c
      # Sem OpenGL no servidor X.
      sed -i 's/  if (!epoxy_has_glx (dpy))/  if (TRUE)/' gdk/x11/gdkglcontext-x11.c
    '';
    mesonFlags = [
      "-Dwayland_backend=false"
      "-Dintrospection=false"
      "-Ddemos=false"
      "-Dexamples=false"
      "-Dtests=false"
      "-Dbuiltin_immodules=all"
      "-Dprint_backends=file"
    ];
  };

  libxml2 = autotools {
    nome = "libxml2";
    origem = rec {
      version = "2.14.6";
      src = pkgs.fetchurl {
        url = "https://download.gnome.org/sources/libxml2/2.14/libxml2-${version}.tar.xz";
        sha256 = "7ce458a0affeb83f0b55f1f4f9e0e55735dbfc1a9de124ee86fb4a66b597203a";
      };
    };
    configureFlags = [
      "--without-python"
      "--without-modules"
      "--without-debug"
    ];
  };

  gtksourceview = meson {
    nome = "gtksourceview4";
    deps = [
      gtk
      libxml2
    ];
    ferramentas = nativas;
    patches = [ ];
    postPatch = ''
      sed -i 's/^gtksource_lib = shared_library(/gtksource_lib = library(/' gtksourceview/meson.build
      sed -i "/^subdir('tests')/d; /^subdir('testsuite')/d; /^subdir('docs')/d" meson.build
    '';
    mesonFlags = [
      "-Dgir=false"
      "-Dvapi=false"
    ];
  };

  # O programa como o Meson o instala, ainda com as chamadas de tipo trocado.
  mousepad-bruto = meson {
    nome = "mousepad-bruto";
    origem = {
      version = "0.7.1";
      src = pkgs.fetchurl {
        url = "https://deb.debian.org/debian/pool/main/m/mousepad/mousepad_0.7.1.orig.tar.xz";
        sha256 = "c91ead8fda175c2b52e35fb81cf33bae8866cc19372d87913e2798cd86aa4a6e";
      };
    };
    deps = [ gtksourceview ];
    ferramentas = nativas ++ [ pkgs.desktop-file-utils ];
    # Os menus se registram sozinhos ao iniciar; sem o "whole", o ligador os
    # descarta, porque ninguém os cita pelo nome.
    postPatch = ''
      sed -i 's/^  link_with: \[/  link_whole: [/' mousepad/meson.build
      grep -q 'link_whole: \[' mousepad/meson.build
    '';
    mesonFlags = [
      "-Dgtksourceview4=enabled"
      "-Dkeyfile-settings=true"
    ];
    maxMemory = 512 * 1024 * 1024;
  };

  # GTK e GLib chamam funções por ponteiros de outro tipo, o que em wasm derruba
  # o programa. Aqui toda chamada por ponteiro passa a ter um tipo só.
  converter =
    {
      nome,
      version,
      programas,
      dados,
      ferramentas ? [ ],
      depends ? [ ],
      revisao ? "0",
    }:
    stdenv.mkDerivation {
      pname = nome;
      inherit version;
      dontUnpack = true;
      nativeBuildInputs = [
        pkgs.binaryen
        pkgs.nodejs
        pkgs.perl
      ]
      ++ ferramentas;
      passthru.apk = {
        inherit depends;
        version = "${version}-r${revisao}";
      };
      installPhase = ''
        mkdir -p $out/bin
        # Só recursos que os navegadores já têm.
        recursos=
        for r in threads bulk-memory bulk-memory-opt mutable-globals sign-ext simd multivalue \
          nontrapping-float-to-int reference-types exception-handling extended-const \
          call-indirect-overlong tail-call; do recursos="$recursos --enable-$r"; done
        for p in ${lib.concatStringsSep " " programas}; do
          wasm-opt --mvp-features $recursos -g --fpcast-emu --pass-arg=max-func-params@24 \
            $p -o $out/bin/$(basename $p)
        done
        ${dados}
        # O caminho da compilação vira barras: "/nix/store/x-gtk/share" passa a ser
        # "//////share", do mesmo tamanho e válido na máquina.
        grep -rlaE '/nix/store/[0-9a-z]{32}-' $out | while read -r a; do
          LC_ALL=C perl -0777 -i -pe 's{/nix/store/[0-9a-z]{32}-[-+._?=0-9A-Za-z]+}{"/" x length($&)}ge' "$a"
        done
        chmod 755 $out/bin/*
        ls -l $out/bin
        for p in $out/bin/*; do
          [ "$(head -c 4 $p | tail -c 3)" != asm ] ||
            node -e 'new WebAssembly.Module(require("fs").readFileSync(process.argv[1]))' $p
        done
      '';
    };

  mousepad = converter {
    nome = "mousepad";
    inherit (mousepad-bruto) version;
    revisao = "1";
    programas = [ "${mousepad-bruto}/bin/mousepad" ];
    depends = [ "gtk-dados" ];
    dados = ''
      mkdir -p $out/share
      cp -r --no-preserve=mode ${mousepad-bruto}/share/{icons,applications} $out/share/
      cp -r ${gtksourceview}/share/gtksourceview-4 $out/share/
    '';
  };

  # O que mais de um programa usa: índice de ícones e configurações.
  gtk-dados = stdenv.mkDerivation {
    pname = "gtk-dados";
    inherit (gtk) version;
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.glib.dev ];
    passthru.apk.replaces = [ "mousepad" ];
    installPhase = ''
      mkdir -p $out/share/glib-2.0/schemas $out/share/icons/hicolor
      cp --no-preserve=mode ${pkgs.hicolor-icon-theme}/share/icons/hicolor/index.theme $out/share/icons/hicolor/
      cp ${gtk}/share/glib-2.0/schemas/*.xml ${mousepad-bruto}/share/glib-2.0/schemas/*.xml \
        $out/share/glib-2.0/schemas/
      glib-compile-schemas $out/share/glib-2.0/schemas
    '';
  };
}
