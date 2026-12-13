{
  lib,
  pkgs,
  inputs,
  self ? null,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  version = "0-unstable-2026-12-13";
  rev = "ffb441eee0a193fb6714010f5eb84794b3edaeab";
  platforms = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  src = pkgs.fetchFromGitHub {
    owner = "Viking602";
    repo = "Kephal";
    inherit rev;
    hash = "sha256-DY5LbmL/w3bCRI4WXld96hpzGlWcUt8f3tOzskB4vwQ=";
  };

  # Match the CEF 158 runtime bundled by upstream's Linux release package.
  # The browser sidecar cannot start without libcef.so and its resource files.
  cefRelease =
    {
      x86_64-linux = {
        platform = "linux64";
        hash = "sha256-wLrHLPC8FeSZQNXll2jGyD9aC4g+euAbAlvzu2lj2wc=";
      };
      aarch64-linux = {
        platform = "linuxarm64";
        hash = "sha256-5fgXik+lk1Wg+25zCebnAoNSrEZTzJ63iGqUeUHgQ8E=";
      };
    }
    .${system} or null;
  cefArchive =
    if isLinux then
      pkgs.fetchurl {
        url = "https://cef-builds.spotifycdn.com/cef_binary_158.0.6%2Bg23f1736%2Bchromium-158.0.8127.89_${cefRelease.platform}_minimal.tar.bz2";
        hash = cefRelease.hash;
      }
    else
      null;

  # gui/build.zig.zon pins this release. Zig's package manager reads the
  # archive from its global cache, so Nix provides it without network access.
  zuiSrc = pkgs.fetchurl {
    url = "https://github.com/bintis/zui/releases/download/v0.1.2/zui-0.1.2.tar.gz";
    hash = "sha256-FbU71BueriMC8pHZHjN4ggMaVQBl/0N7hMRnPVIyFyc=";
  };
  zuiCacheName = "zui-0.1.2-lz4cWg_xBgDAeL_AJpaTCToS5zYT9FDR2eWo7lykMZAq.tar.gz";

  # gui/src/rich/terminal_vt.zig dlopens libghostty-vt. Upstream pins the build
  # (scripts/ghostty-vt.pin) because the Zig ABI changes between Ghostty
  # releases; nixpkgs' libghostty-vt 1.0.2 fails with IncompatibleAbi. Use the
  # same release binaries upstream pins, for exactly the supported platforms.
  ghosttyVt =
    {
      x86_64-linux = {
        file = "libghostty-vt.so";
        url = "https://github.com/egoist/mygo/releases/download/libghostty-vt-befcdfd2c3a1/libghostty-vt-linux-amd64.so";
        hash = "sha256-nc2K8N5nd4pWH0NstnOp+xc4vo+gCEna1JYGuu0eV9c=";
      };
      aarch64-linux = {
        file = "libghostty-vt.so";
        url = "https://github.com/egoist/mygo/releases/download/libghostty-vt-befcdfd2c3a1/libghostty-vt-linux-arm64.so";
        hash = "sha256-+xY/jxIyBpVnUfHE8DA7QImVE7fcFxqKuNhbp81UG8A=";
      };
      aarch64-darwin = {
        file = "libghostty-vt.dylib";
        url = "https://github.com/egoist/mygo/releases/download/libghostty-vt-befcdfd2c3a1/libghostty-vt-darwin-arm64.dylib";
        hash = "sha256-bzhdMiH4x3a6QFMNubr4xxR4kHiXlZhJiW7rDdvxa0E=";
      };
    }
    .${system} or (throw "kephal-zui: no pinned libghostty-vt for ${system}");

  ghosttyVtLib = pkgs.stdenv.mkDerivation {
    pname = "libghostty-vt";
    inherit version;
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = lib.optionals isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = lib.optionals isLinux [ pkgs.stdenv.cc.cc.lib ];
    installPhase = ''
      runHook preInstall
      install -Dm755 ${pkgs.fetchurl { inherit (ghosttyVt) url hash; }} "$out/lib/${ghosttyVt.file}"
      runHook postInstall
    '';
  };

  # Keep Zig's caches inside the build directory: $HOME is not writable in the
  # Nix sandbox.
  zigCache = ''
    export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
    export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
    mkdir -p "$ZIG_GLOBAL_CACHE_DIR" "$ZIG_LOCAL_CACHE_DIR"
  '';

  guiBuildInputs =
    with pkgs;
    [
      freetype
      harfbuzz
    ]
    ++ lib.optionals isLinux [
      fontconfig
      libX11
      libxkbcommon
      vulkan-loader
      wayland
    ];

  guiNativeBuildInputs = with pkgs; [
    pkg-config
    vulkan-headers
    wayland-protocols
    zig
  ];

  guiSearchPrefixes =
    with pkgs;
    [
      freetype
      harfbuzz
    ]
    ++ lib.optionals isLinux [
      libX11
      libxkbcommon
      vulkan-loader
      wayland
    ];
  guiSearchFlags = lib.concatMapStringsSep " " (pkg: "--search-prefix ${pkg}") guiSearchPrefixes;

  # Direct and transitive shared-object dependencies of the CEF 158 runtime.
  # The runtime is supplied at run time (CEF_PATH or Kephal's browser-engine
  # cache) and loaded with dlopen, so autoPatchelfHook never sees it: every
  # library libcef.so needs has to be on the wrapper's search path.
  cefRuntimeLibraries = with pkgs; [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    libXcomposite
    libXdamage
    libXext
    libXfixes
    libXrandr
    libgbm
    libxcb
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    udev
  ];
  guiRuntimeLibraries =
    with pkgs;
    [
      freetype
      harfbuzz
    ]
    ++ lib.optionals isLinux [
      fontconfig
      libX11
      libxkbcommon
      vulkan-loader
      wayland
    ];
  runtimeLibraries = lib.optionals isLinux (guiRuntimeLibraries ++ cefRuntimeLibraries);

  cefAdditionalRuntimeLibraryFiles = [
    "libnspr4.so"
    "libnss3.so"
    "libnssutil3.so"
    "libsmime3.so"
    "libdbus-1.so.3"
    "libcups.so.2"
    "libXcomposite.so.1"
    "libXdamage.so.1"
    "libXext.so.6"
    "libXfixes.so.3"
    "libXrandr.so.2"
    "libgbm.so.1"
    "libexpat.so.1"
    "libxkbcommon.so.0"
    "libxcb.so.1"
    "libudev.so.1"
    "libgcc_s.so.1"
    "libglib-2.0.so.0"
    "libgobject-2.0.so.0"
    "libgio-2.0.so.0"
    "libatk-1.0.so.0"
    "libatk-bridge-2.0.so.0"
    "libatspi.so.0"
    "libcairo.so.2"
    "libpango-1.0.so.0"
    "libasound.so.2"
  ];

  # The GUI shells out for everything it cannot do in-process: clipboard
  # (wl-copy/wl-paste) and URL/path opening (xdg-open). wl-copy re-execs `cat`
  # to read its stdin, hence coreutils.
  runtimeTools =
    with pkgs;
    [
      bash
      coreutils
      curl
      glib
      libnotify
      xdg-utils
    ]
    ++ lib.optionals isLinux [
      wl-clipboard
      xclip
    ];

  cefRuntime =
    if isLinux then
      pkgs.stdenv.mkDerivation {
        pname = "kephal-zui-cef-runtime";
        version = "158.0.6";
        dontUnpack = true;

        installPhase = ''
          runHook preInstall
          archiveRoot="$TMPDIR/cef-runtime"
          mkdir -p "$archiveRoot" "$out"
          tar -xjf ${cefArchive} -C "$archiveRoot" --strip-components=1
          cp -a "$archiveRoot/Release/." "$out/"
          cp -a "$archiveRoot/Resources/." "$out/"
          for doc in CREDITS.html LICENSE.txt; do
            if [ -f "$archiveRoot/$doc" ]; then
              cp -f "$archiveRoot/$doc" "$out/$doc"
            fi
          done
          find "$out" -maxdepth 1 \
            \( -name '*.a' -o -name '*.lib' -o -name 'chrome-sandbox' \) \
            -delete
          runHook postInstall
        '';
      }
    else
      null;

  desktopItem = pkgs.makeDesktopItem {
    name = "kephal-zui";
    desktopName = "Kephal ZUI (Experimental)";
    comment = "Experimental Zig and Vulkan desktop for the Kephal multi-agent workbench";
    exec = "kephal-zui %U";
    icon = "kephal-zui";
    categories = [ "Development" ];
    startupWMClass = "kephal";
  };

  daemon = pkgs.stdenv.mkDerivation {
    pname = "kephal-zui-daemon";
    inherit version src;
    patches = [
      ./browser-engine-env.patch
      ./opencode-quota-endpoint.patch
      ./codex-responses-route.patch
    ];

    nativeBuildInputs = [ pkgs.zig ] ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.curl ];

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      ${zigCache}
      (
        cd daemon
        zig build -Doptimize=ReleaseFast --search-prefix ${pkgs.curl}
      )
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 daemon/zig-out/bin/kephal "$out/bin/kephal"
      runHook postInstall
    '';

    meta = {
      description = "Kephal daemon and CLI for the experimental ZUI desktop";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal";
      platforms = platforms;
    };
  };

  browserEngine = pkgs.stdenv.mkDerivation {
    pname = "kephal-zui-browser-engine";
    inherit version src;

    nativeBuildInputs = [ pkgs.zig ] ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      ${zigCache}
      (
        cd browser-engine
        zig build -Doptimize=ReleaseFast
      )
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 browser-engine/zig-out/bin/kephal-browser-engine \
        "$out/bin/kephal-browser-engine"
      install -Dm755 browser-engine/zig-out/bin/kephal-browser-engine-helper \
        "$out/bin/kephal-browser-engine-helper"
      runHook postInstall
    '';

    meta = {
      description = "Pure-Zig CEF 158 browser engine sidecar for Kephal";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      platforms = platforms;
    };
  };

  gui = pkgs.stdenv.mkDerivation {
    pname = "kephal-gui";
    inherit version src;
    patches = [
      ./helper-env.patch
      ./lossy-utf8.patch
      ./notification-click.patch
      ./tray.patch
      ./niri-focus.patch
      ./window-show.patch
      ./shell-detect.patch
      ./notification-timeout.patch
      ./browser-ime.patch
      ./drop-manual-quota.patch
    ];

    nativeBuildInputs = guiNativeBuildInputs ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = guiBuildInputs;

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      ${zigCache}
      mkdir -p "$ZIG_GLOBAL_CACHE_DIR/p"
      cp ${zuiSrc} "$ZIG_GLOBAL_CACHE_DIR/p/${zuiCacheName}"
      export ZUI_VULKAN_INCLUDE="${pkgs.vulkan-headers}/include"
      ${lib.optionalString isDarwin ''
        export SDKROOT="${pkgs.apple-sdk.sdkroot}"
        export NIX_CFLAGS_COMPILE+=" -iframework $SDKROOT/System/Library/Frameworks"
        export NIX_CFLAGS_COMPILE+=" -isystem $SDKROOT/usr/include"
        export NIX_LDFLAGS+=" -L$SDKROOT/usr/lib"
      ''}
      (
        cd gui
        zig build gui -Doptimize=ReleaseSafe \
          -Dfreetype-prefix=${lib.getDev pkgs.freetype} \
          -Dharfbuzz-prefix=${lib.getDev pkgs.harfbuzz} \
          ${guiSearchFlags}
      )
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 gui/zig-out/bin/kephal-gui "$out/bin/kephal-gui"
      runHook postInstall
    '';

    enableParallelBuilding = true;

    meta = {
      description = "Pure-Zig Vulkan GUI for Kephal";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal-gui";
      platforms = platforms;
    };
  };

  # GTK owns the StatusNotifier icon and menu in a child process, so the
  # Vulkan GUI never links GTK. The GUI drives it over stdin/stdout.
  trayHelper = lib.optionalAttrs isLinux (
    pkgs.stdenv.mkDerivation {
      pname = "kephal-zui-tray";
      inherit version;

      dontUnpack = true;
      nativeBuildInputs = [
        pkgs.pkg-config
        pkgs.wrapGAppsHook3
        pkgs.autoPatchelfHook
      ];
      buildInputs = [
        pkgs.gtk3
        pkgs.libayatana-appindicator
      ];

      buildPhase = ''
        runHook preBuild
        $CC -O2 -Wall -Wextra -o kephal-zui-tray ${./tray.c} \
          $(pkg-config --cflags --libs gtk+-3.0 ayatana-appindicator3-0.1)
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        install -Dm755 kephal-zui-tray "$out/bin/kephal-zui-tray"
        # The stable Kephal tray uses the same brand mark, so badge the ZUI
        # icon with a "Z" to keep the two trays distinguishable in the panel.
        mkdir -p "$out/share/icons/hicolor/scalable/apps"
        sed 's|</svg>|<circle cx="84" cy="36" r="13" fill="#101418"/><path d="M79 30h10L79 42h10" fill="none" stroke="#7EE0D3" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>|' \
          ${src}/assets/brand/mark-small-color-ondark.svg \
          > "$out/share/icons/hicolor/scalable/apps/kephal-zui.svg"
        runHook postInstall
      '';

      meta = {
        description = "StatusNotifier tray helper for the Kephal ZUI desktop";
        homepage = "https://github.com/Viking602/Kephal";
        license = lib.licenses.mit;
        mainProgram = "kephal-zui-tray";
        platforms = lib.platforms.linux;
      };
    }
  );

  kephal-zui = pkgs.stdenv.mkDerivation {
    pname = "kephal-zui";
    inherit version;

    nativeBuildInputs = [ pkgs.makeWrapper ];
    buildInputs = runtimeLibraries;
    dontUnpack = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/bin/Kephal Browser Engine" \
        "$out/share/applications" \
        "$out/share/icons/hicolor/scalable/apps"

      install -Dm755 ${daemon}/bin/kephal "$out/bin/kephal"
      install -Dm755 ${gui}/bin/kephal-gui "$out/bin/kephal-gui"
      install -Dm755 ${browserEngine}/bin/kephal-browser-engine \
        "$out/bin/Kephal Browser Engine/kephal-browser-engine"
      install -Dm755 ${browserEngine}/bin/kephal-browser-engine-helper \
        "$out/bin/Kephal Browser Engine/kephal-browser-engine-helper"
      ${lib.optionalString isLinux ''
        cp -a ${cefRuntime}/. "$out/bin/Kephal Browser Engine/"
      ''}

      makeWrapper "$out/bin/kephal-gui" "$out/bin/kephal-zui" \
        --prefix PATH : ${lib.makeBinPath runtimeTools} \
        --set KEPHAL_GHOSTTY_VT_LIB ${ghosttyVtLib}/lib/${ghosttyVt.file} \
        ${lib.optionalString isLinux "--set KEPHAL_ZUI_TRAY_HELPER ${trayHelper}/bin/kephal-zui-tray"} \
        ${lib.optionalString isLinux ''--set-default CEF_PATH "$out/bin/Kephal Browser Engine"''} \
        ${lib.optionalString isLinux "--prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibraries}"}

      install -Dm644 ${src}/assets/brand/mark-color-ondark.svg \
        "$out/share/icons/hicolor/scalable/apps/kephal-zui.svg"
      install -Dm644 ${desktopItem}/share/applications/kephal-zui.desktop \
        "$out/share/applications/kephal-zui.desktop"

      runHook postInstall
    '';

    passthru = {
      inherit
        daemon
        gui
        browserEngine
        cefRuntime
        ;
      runtimeLibraries = runtimeLibraries;
    }
    // lib.optionalAttrs isLinux { inherit trayHelper; };

    meta = {
      description = "Experimental ZUI and Vulkan desktop for the Kephal multi-agent workbench";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal-zui";
      sourceProvenance = with lib.sourceTypes; [
        fromSource
        binaryNativeCode
      ];
    };
  };
in
lib.optionalAttrs (builtins.elem system platforms) {
  packages.kephal-zui = kephal-zui;

  checks = lib.optionalAttrs isLinux {
    kephal-zui-runtime = pkgs.runCommand "kephal-zui-runtime-check" { } ''
      export HOME="$(mktemp -d)"
      export XDG_CONFIG_HOME="$HOME/.config"
      export XDG_DATA_HOME="$HOME/.local/share"
      export XDG_CACHE_HOME="$HOME/.cache"
      mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"

      runtimeLibraryPath="${lib.makeLibraryPath runtimeLibraries}"
      IFS=: read -r -a runtimeLibraryDirs <<< "$runtimeLibraryPath"
      for library in ${lib.escapeShellArgs cefAdditionalRuntimeLibraryFiles}; do
        found=0
        for libraryDir in "''${runtimeLibraryDirs[@]}"; do
          if [ -e "$libraryDir/$library" ]; then
            found=1
            break
          fi
        done
        if [ "$found" -ne 1 ]; then
          printf 'missing CEF runtime dependency in Kephal ZUI library path: %s\n' "$library" >&2
          exit 1
        fi
      done

      test -x ${kephal-zui}/bin/kephal-zui
      test -x ${kephal-zui}/bin/kephal
      test -x ${kephal-zui}/bin/kephal-gui
      test -x "${kephal-zui}/bin/Kephal Browser Engine/kephal-browser-engine"
      test -x "${kephal-zui}/bin/Kephal Browser Engine/kephal-browser-engine-helper"
      test -s "${kephal-zui}/bin/Kephal Browser Engine/libcef.so"
      test -s "${kephal-zui}/bin/Kephal Browser Engine/resources.pak"
      test -d "${kephal-zui}/bin/Kephal Browser Engine/locales"
      test -s ${kephal-zui}/share/applications/kephal-zui.desktop
      test -s ${kephal-zui}/share/icons/hicolor/scalable/apps/kephal-zui.svg
      grep -qx 'Exec=kephal-zui %U' ${kephal-zui}/share/applications/kephal-zui.desktop
      grep -qx 'Icon=kephal-zui' ${kephal-zui}/share/applications/kephal-zui.desktop
      grep -qx 'StartupWMClass=kephal' ${kephal-zui}/share/applications/kephal-zui.desktop

      # Clipboard helpers are exec'd by name, so they must be on the
      # wrapper's PATH.
      for helper in "${pkgs.wl-clipboard}/bin/wl-copy" "${pkgs.wl-clipboard}/bin/wl-paste" \
        "${pkgs.coreutils}/bin/cat" "${pkgs.xclip}/bin/xclip"; do
        grep -q "$(dirname "$helper")" ${kephal-zui}/bin/kephal-zui
      done

      version=$(${kephal-zui}/bin/kephal --version)
      case "$version" in
        "kephal 0.2.0-zig"*) ;;
        *)
          printf 'unexpected Kephal ZUI daemon version output:\n%s\n' "$version" >&2
          exit 1
          ;;
      esac

      touch "$out"
    '';
  };
}
