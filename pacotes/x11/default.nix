# Xvfb ligado à página, IceWM e st, compilados para wasm.
{
  lib,
  pkgs,
  stdenv,
  zlib,
  openssl,
}:

let
  # As bibliotecas são instaladas com prefixo "/"; --define-prefix troca pelo
  # caminho real e --static traz as dependências privadas.
  pkgconf = pkgs.writeShellScriptBin "pkg-config" ''
    exec ${pkgs.pkg-config-unwrapped}/bin/pkg-config --define-prefix --static "$@"
  '';

  # Cabeçalhos e dados, iguais em qualquer arquitetura.
  comuns = [
    pkgs.xorgproto
    pkgs.xtrans
    pkgs.xcb-proto
    pkgs.font-util
    pkgs.util-macros
  ];

  montar =
    {
      nome,
      origem ? pkgs.${nome},
      deps ? [ ],
      ferramentas ? [ ],
      ...
    }@args:
    let
      todas = lib.unique (deps ++ lib.concatMap (d: d.todas or [ ]) deps);
      caminhos = lib.concatMap (d: [
        "${d}/lib/pkgconfig"
        "${d}/share/pkgconfig"
      ]) (todas ++ comuns);
    in
    stdenv.mkDerivation (
      {
        pname = nome;
        inherit (origem) version src;
        nativeBuildInputs = [
          pkgconf
          pkgs.pkg-config-unwrapped
        ]
        ++ ferramentas;
        buildInputs = todas ++ [
          pkgs.xorgproto
          pkgs.xtrans
        ];
        PKG_CONFIG = "${pkgconf}/bin/pkg-config";
        PKG_CONFIG_PATH = lib.concatStringsSep ":" caminhos;
        enableParallelBuilding = true;
        passthru = { inherit todas; };
      }
      // removeAttrs args [
        "nome"
        "origem"
        "deps"
        "ferramentas"
      ]
    );

  # Chamar função por ponteiro de outro tipo derruba o programa em wasm.
  avisos = "-Wcast-function-type-mismatch";

  autotools =
    args:
    montar (
      {
        NIX_CFLAGS_COMPILE = avisos;
        dontDisableStatic = true;
        # O libtool confiaria no prefixo "/" gravado neles; o pkg-config basta.
        postFixup = "rm -f $out/lib/*.la";
      }
      // args
      // {
        configureFlags = [
          "--enable-static"
          "--disable-shared"
        ]
        ++ (args.configureFlags or [ ]);
      }
    );

  meson =
    {
      programa ? pkgs.meson,
      ...
    }@args:
    montar (
      {
        NIX_CFLAGS_COMPILE = avisos;
        # O wasm-ld resolve ciclos sozinho e não aceita estas opções.
        postConfigure = ''
          sed -i 's/ -Wl,--start-group / /g; s/ -Wl,--end-group//g' build.ninja
        '';
      }
      // removeAttrs args [ "programa" ]
      // {
        ferramentas = [
          programa
          pkgs.ninja
        ]
        ++ (args.ferramentas or [ ]);
        mesonFlags = [
          "-Ddefault_library=static"
          "-Dprefer_static=true"
        ]
        ++ (args.mesonFlags or [ ]);
      }
    );
in
rec {
  inherit autotools meson;

  expat = autotools {
    nome = "expat";
    configureFlags = [
      "--without-docbook"
      "--without-examples"
      "--without-tests"
      "--without-xmlwf"
    ];
  };
  libpng = autotools {
    nome = "libpng";
    deps = [ zlib ];
    configureFlags = [
      "--disable-tools"
      "--disable-tests"
    ];
  };
  freetype = autotools {
    nome = "freetype";
    deps = [
      zlib
      libpng
    ];
    CC_BUILD = "${pkgs.stdenv.cc}/bin/cc";
    configureFlags = [
      "--with-harfbuzz=no"
      "--with-brotli=no"
      "--with-bzip2=no"
    ];
  };
  fontconfig = autotools {
    nome = "fontconfig";
    deps = [
      freetype
      expat
    ];
    ferramentas = [
      pkgs.gperf
      pkgs.python3
    ];
    configureFlags = [
      "--with-arch=wasm32"
      "ac_cv_va_copy=C99"
      "--sysconfdir=/etc"
      "--localstatedir=/var"
      "--with-cache-dir=/var/cache/fontconfig"
      "--with-default-fonts=/usr/share/fonts"
      "--disable-docs"
      "--disable-cache-build"
      "--disable-nls"
    ];
  };
  pixman = meson {
    nome = "pixman";
    mesonAutoFeatures = "auto";
    mesonFlags = [
      "-Dtests=disabled"
      "-Ddemos=disabled"
      "-Dgtk=disabled"
      "-Dlibpng=disabled"
      "-Dopenmp=disabled"
    ];
  };

  libxau = autotools { nome = "libxau"; };
  libxdmcp = autotools {
    nome = "libxdmcp";
    configureFlags = [ "--disable-docs" ];
  };
  libxcb = autotools {
    nome = "libxcb";
    deps = [
      libxau
      libxdmcp
    ];
    ferramentas = [ pkgs.python3 ];
    configureFlags = [
      "--without-doxygen"
      "--disable-devel-docs"
    ];
    postPatch = "patchShebangs --build .";
  };
  libx11 = autotools {
    nome = "libx11";
    deps = [ libxcb ];
    CC_FOR_BUILD = "${pkgs.stdenv.cc}/bin/cc";
    configureFlags = [
      "--enable-malloc0returnsnull"
      "--disable-specs"
      "--disable-loadable-i18n"
      "--disable-loadable-xcursor"
      "--disable-thread-safety-constructor"
      "ac_cv_path_RAWCPP=${pkgs.stdenv.cc}/bin/cpp"
    ];
  };
  libxext = autotools {
    nome = "libxext";
    deps = [ libx11 ];
    configureFlags = [
      "--enable-malloc0returnsnull"
      "--disable-specs"
    ];
  };
  libxrender = autotools {
    nome = "libxrender";
    deps = [ libx11 ];
    configureFlags = [ "--enable-malloc0returnsnull" ];
  };
  libxfixes = autotools {
    nome = "libxfixes";
    deps = [ libx11 ];
  };
  libxdamage = autotools {
    nome = "libxdamage";
    deps = [ libxfixes ];
  };
  libxcomposite = autotools {
    nome = "libxcomposite";
    deps = [ libxfixes ];
  };
  libxcursor = autotools {
    nome = "libxcursor";
    deps = [
      libxrender
      libxfixes
    ];
  };
  libxrandr = autotools {
    nome = "libxrandr";
    deps = [
      libxext
      libxrender
    ];
    configureFlags = [ "--enable-malloc0returnsnull" ];
  };
  libxpm = autotools {
    nome = "libxpm";
    deps = [ libxext ];
    ferramentas = [ pkgs.gettext ];
    # Descompactar .xpm.gz usaria fork().
    configureFlags = [
      "--disable-open-zfile"
      "--disable-nls"
    ];
  };
  libxft = autotools {
    nome = "libxft";
    deps = [
      libxrender
      fontconfig
    ];
  };
  libxkbfile = meson {
    nome = "libxkbfile";
    deps = [ libx11 ];
  };
  libfontenc = autotools {
    nome = "libfontenc";
    deps = [ zlib ];
  };
  libxfont2 = autotools {
    nome = "libxfont_2";
    deps = [
      libfontenc
      freetype
    ];
    configureFlags = [
      "--disable-fc"
      "--enable-builtins"
      "--disable-devel-docs"
    ];
  };

  xkbcomp = autotools {
    nome = "xkbcomp";
    deps = [ libxkbfile ];
    ferramentas = [
      pkgs.autoreconfHook
      pkgs.util-macros
      pkgs.bison
    ];
    configureFlags = [ "--with-xkb-config-root=/share/X11/xkb" ];
  };

  xvfb = meson {
    nome = "xvfb-pagina";
    origem = pkgs.xorg-server;
    deps = [
      pixman
      libxkbfile
      libxfont2
      libxau
      openssl
    ];
    patches = [ ./xserver-pagina.patch ];
    postPatch = ''
      cp ${./pagina.c} hw/vfb/pagina.c
      cp ${./pagina.h} hw/vfb/pagina.h
      # A musl traz o símbolo, mas em wasm não há mmap().
      sed -i "/^    subdir('test')/d" meson.build
      sed -i "s/^conf_data.set('HAVE_MMAP', .*/conf_data.set('HAVE_MMAP', false)/" include/meson.build
      sed -i "s/^conf_data.set('BUSFAULT', .*/conf_data.set('BUSFAULT', false)/" include/meson.build
    '';
    mesonFlags = [
      "-Dxvfb=true"
      "-Dxorg=false"
      "-Dxephyr=false"
      "-Dxnest=false"
      "-Dxwin=false"
      "-Dxquartz=false"
      "-Dglamor=false"
      "-Dglx=false"
      "-Dxdmcp=false"
      "-Dxdm-auth-1=false"
      "-Dsecure-rpc=false"
      "-Dinput_thread=false"
      "-Dint10=false"
      "-Dpciaccess=false"
      "-Dudev=false"
      "-Dudev_kms=false"
      "-Dhal=false"
      "-Dsystemd_logind=false"
      "-Dvgahw=false"
      "-Dmitshm=false"
      "-Dagp=false"
      "-Ddri1=false"
      "-Ddri2=false"
      "-Ddri3=false"
      "-Ddrm=false"
      "-Dlinux_apm=false"
      "-Dlinux_acpi=false"
      "-Dxf86-input-inputtest=false"
      "-Dxselinux=false"
      "-Ddocs=false"
      "-Ddevel-docs=false"
      "-Dsha1=libcrypto"
      "-Ddefault_font_path=built-ins"
      "-Dlog_dir=/var/log"
      "-Dxkb_bin_dir=/bin"
      "-Dxkb_dir=/share/X11/xkb"
      "-Dxkb_output_dir=/tmp"
      "-Dxkb_default_layout=br"
    ];
    postInstall = "rm -rf $out/share/man $out/lib";
  };

  icewm = montar {
    nome = "icewm";
    deps = [
      libpng
      libxpm
      libxft
      libxrandr
      libxcomposite
      libxdamage
      libxcursor
    ];
    ferramentas = [
      pkgs.cmake
      pkgs.perl
    ];
    patches = [ ./icewm-sem-fork.patch ];
    # O icecursor só existe com Imlib2 ou GdkPixbuf.
    postPatch = ''
      sed -i '/icecursor/d' src/CMakeLists.txt
      # Com prefixo "/", "//bin" seria um caminho de rede para o CMake.
      sed -i 's#''${CMAKE_INSTALL_PREFIX}/#/#g' CMakeLists.txt
    '';
    NIX_CFLAGS_COMPILE = avisos;
    cmakeFlags = [
      "-DPKG_CONFIG_EXECUTABLE=${pkgconf}/bin/pkg-config"
      "-DCFGDIR=/etc/icewm"
      "-DUSE_WLASNEEDED=off"
      "-DDOCDIR=/share/doc/icewm"
      "-DXTERMCMD=st"
      "-DCONFIG_IMLIB2=off"
      "-DCONFIG_XPM=on"
      "-DCONFIG_LIBPNG=on"
      "-DCONFIG_SESSION=off"
      "-DCONFIG_FRIBIDI=off"
      "-DENABLE_NLS=off"
      "-DXINERAMA=off"
      "-DHAVE_XRES=off"
      "-DCONFIG_DEFAULT_THEME=win95/default.theme"
    ];
    postInstall = "rm -rf $out/share/doc $out/share/man";
  };

  st = montar {
    nome = "st";
    deps = [ libxft ];
    patches = [ ./st-sem-fork.patch ];
    NIX_CFLAGS_COMPILE = avisos;
    postPatch = ''
      sed -i 's/^LIBS = .*/LIBS = `$(PKG_CONFIG) --libs x11 xft fontconfig freetype2` \\/;
        s/^INCS = .*/INCS = `$(PKG_CONFIG) --cflags x11 xft` \\/' config.mk
    '';
    installPhase = "install -Dm755 st $out/bin/st";
  };

  # Fontes, mapas de teclado e tabelas de acentuação.
  dados = stdenv.mkDerivation {
    pname = "dados-x11";
    version = "1";
    dontUnpack = true;
    installPhase = ''
      mkdir -p $out/share/X11/xkb $out/share/X11/locale $out/etc/fonts $out/usr/share/fonts
      cp -rL ${pkgs.xkeyboard-config}/share/X11/xkb/{compat,keycodes,rules,symbols,types,geometry} $out/share/X11/xkb/
      cp -r ${libx11}/share/X11/locale/{locale.alias,locale.dir,compose.dir,C,en_US.UTF-8} $out/share/X11/locale/
      cp ${./fonts.conf} $out/etc/fonts/fonts.conf
      cp ${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSans{,-Bold,Mono,Mono-Bold}.ttf $out/usr/share/fonts/
      install -Dm755 -t $out/bin ${./area-de-trabalho} ${./sessao-x11}
      mv $out/bin/*area-de-trabalho $out/bin/area-de-trabalho
      mv $out/bin/*sessao-x11 $out/bin/sessao-x11
      cp -r ${./icewm} $out/etc/icewm
      chmod -R u+w $out
    '';
  };

  pacotes = [
    xvfb
    xkbcomp
    icewm
    st
    dados
  ];

  # Tudo num arquivo só, que a página instala no primeiro uso.
  arquivo =
    pkgs.runCommand "x11.tar.gz"
      {
        nativeBuildInputs = [ pkgs.python3 ];
      }
      ''
        mkdir raiz
        for p in ${lib.concatStringsSep " " pacotes}; do cp -r --no-preserve=mode,ownership $p/. raiz/; done
        rm -rf raiz/nix-support
        chmod 755 raiz/bin/*
        ! grep -rlE '/nix/store/[0-9a-z]{32}-' raiz
        tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -C raiz -c . | gzip -9n > $out
      '';
}
