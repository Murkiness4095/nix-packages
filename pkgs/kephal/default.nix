{
  lib,
  pkgs,
  inputs,
  self ? null,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  version = "0-unstable-2026-12-24";
  rev = "9a4040285887d089d0bd7554df18fff40d1cc212";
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
    hash = "sha256-FlrNk6T6x59C5YygDTvwxCd0m7LTuXnFzwM2v5uUMwc=";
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

  # gui/build.zig.zon pins this release.
  zuiSrc = pkgs.fetchurl {
    url = "https://github.com/bintis/zui/releases/download/v0.1.2/zui-0.1.2.tar.gz";
    hash = "sha256-FbU71BueriMC8pHZHjN4ggMaVQBl/0N7hMRnPVIyFyc=";
  };
  # zui converts the GPU timestamp delta to u64 without a range check. The
  # Vulkan timestamp counter wraps when timestampValidBits is below 64, and
  # ReleaseSafe turns the wrapped value into an integerPartOutOfBounds panic
  # that kills the GUI. Apply the fix as a path dependency so Zig's package
  # hash does not have to be recomputed.
  zui = pkgs.runCommand "zui-0.1.2-patched" { nativeBuildInputs = [ pkgs.patch ]; } ''
    mkdir -p $out
    tar -xzf ${zuiSrc} -C $out --strip-components=1
    chmod -R u+w $out
    patch -p1 -d $out < ${./zui-timestamp-wrap.patch}
  '';

  # Zig resolves non-vendored dependencies by the hashes in build.zig.zon.
  # shared/build.zig.zon pins zoxy-io/h2, and shared/vendor/h3 pins the same
  # zoxy-io/hpack. Pre-populate the package cache so sandboxed builds stay
  # offline.
  h2Hash = "h2-0.0.0--ngLt3paAwAQ-uHQ-iI5k5VsIYc3EGztzQF-c2OBj1Z_";
  h2Src = pkgs.fetchurl {
    url = "https://codeload.github.com/zoxy-io/h2/tar.gz/0bf1c5dae993a8cd81770606da72403395526621";
    hash = "sha256-fjsb0ElPMoY2Hr8sEnSGPtf74QoSOqu3iZJbEk3vqo8=";
  };
  hpackHash = "hpack-0.0.0-rFnmJ4OjAwA-jppLCaKRg4DQCJooEkRQNjPQhOU3RG4R";
  hpackSrc = pkgs.fetchurl {
    url = "https://codeload.github.com/zoxy-io/hpack/tar.gz/2fd3820c199de0399f3b829eecc933f8b818d2dd";
    hash = "sha256-Y1h5p6Cc7d9g+Ki3p4Dw/ZtsfmAAFNeX+NVz8b+NjXM=";
  };
  zigDeps =
    pkgs.runCommand "kephal-zig-deps"
      {
        nativeBuildInputs = [
          pkgs.gnutar
          pkgs.gzip
        ];
      }
      ''
        mkdir -p "$out/${h2Hash}" "$out/${hpackHash}"
        tar -xzf ${h2Src} --strip-components=1 -C "$out/${h2Hash}"
        tar -xzf ${hpackSrc} --strip-components=1 -C "$out/${hpackHash}"
      '';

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
    .${system} or (throw "kephal: no pinned libghostty-vt for ${system}");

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
      git
      glib
      libnotify
      xdg-utils
    ]
    ++ lib.optionals isLinux [
      zenity
      wl-clipboard
      xclip
    ];

  cefRuntime =
    if isLinux then
      pkgs.stdenv.mkDerivation {
        pname = "kephal-cef-runtime";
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

  daemon = pkgs.stdenv.mkDerivation {
    pname = "kephal-daemon";
    inherit version src;
    patches = [
      ./anthropic-bridge-protocol.patch
      ./omp-daemon.patch
      ./omp-retry.patch
      ./auto-effort.patch
      ./history-usage.patch
      ./queued-run-recovery.patch
      ./watchdog-tool-end.patch
    ];
    nativeBuildInputs = [ pkgs.zig ] ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.curl ];

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      ${zigCache}
      (
        cd daemon
        zig build -Doptimize=ReleaseFast -Dcpu=baseline \
          --search-prefix ${pkgs.curl} --system ${zigDeps}
      )
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 daemon/zig-out/bin/kephal "$out/bin/kephal"
      runHook postInstall
    '';

    meta = {
      description = "Kephal daemon, CLI and GUI launcher";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal";
      platforms = platforms;
    };
  };

  browserEngine = pkgs.stdenv.mkDerivation {
    pname = "kephal-browser-engine";
    inherit version src;

    nativeBuildInputs = [ pkgs.zig ] ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      ${zigCache}
      (
        cd browser-engine
        zig build -Doptimize=ReleaseFast -Dcpu=baseline --system ${zigDeps}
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
      ./zui-path.patch
      ./omp-gui.patch
      ./auto-effort.patch
    ];

    nativeBuildInputs = guiNativeBuildInputs ++ lib.optionals isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = guiBuildInputs;

    dontConfigure = true;
    buildPhase = ''
      runHook preBuild
      ${zigCache}
      cp --recursive ${zui} gui/third_party/zui
      export ZUI_VULKAN_INCLUDE="${pkgs.vulkan-headers}/include"
      ${lib.optionalString isDarwin ''
        export SDKROOT="${pkgs.apple-sdk.sdkroot}"
        export NIX_CFLAGS_COMPILE+=" -iframework $SDKROOT/System/Library/Frameworks"
        export NIX_CFLAGS_COMPILE+=" -isystem $SDKROOT/usr/include"
        export NIX_LDFLAGS+=" -L$SDKROOT/usr/lib"
      ''}
      (
        cd gui
        zig build gui -Doptimize=ReleaseSafe -Dcpu=baseline \
          --system ${zigDeps} \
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

  kephal = pkgs.stdenv.mkDerivation {
    pname = "kephal";
    inherit version;

    nativeBuildInputs = [ pkgs.makeWrapper ];
    buildInputs = runtimeLibraries;
    dontUnpack = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/bin/Kephal Browser Engine" \
        "$out/share/applications" \
        "$out/share/icons/hicolor/scalable/apps"

      # Wrap the unified launcher so `kephal` (no subcommand) can find the GUI
      # sidecar and its runtime files. The raw binary stays available for
      # debugging under its own name.
      install -Dm755 ${daemon}/bin/kephal "$out/bin/kephal-unwrapped"
      install -Dm755 ${gui}/bin/kephal-gui "$out/bin/kephal-gui"
      install -Dm755 ${browserEngine}/bin/kephal-browser-engine \
        "$out/bin/Kephal Browser Engine/kephal-browser-engine"
      install -Dm755 ${browserEngine}/bin/kephal-browser-engine-helper \
        "$out/bin/Kephal Browser Engine/kephal-browser-engine-helper"
      ${lib.optionalString isLinux ''
        cp -a ${cefRuntime}/. "$out/bin/Kephal Browser Engine/"
      ''}

      makeWrapper "$out/bin/kephal-unwrapped" "$out/bin/kephal" \
        --prefix PATH : ${lib.makeBinPath runtimeTools} \
        --set KEPHAL_GHOSTTY_VT_LIB ${ghosttyVtLib}/lib/${ghosttyVt.file} \
        ${lib.optionalString isLinux ''--set-default CEF_PATH "$out/bin/Kephal Browser Engine"''} \
        ${lib.optionalString isLinux "--prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibraries}"}

      install -Dm644 ${src}/assets/brand/mark-color-ondark.svg \
        "$out/share/icons/hicolor/scalable/apps/kephal.svg"
      install -Dm644 ${src}/packaging/linux/kephal.desktop \
        "$out/share/applications/kephal.desktop"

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
    };

    meta = {
      description = "Kephal multi-agent workbench with a Vulkan GUI";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal";
      sourceProvenance = with lib.sourceTypes; [
        fromSource
        binaryNativeCode
      ];
    };
  };
in
lib.optionalAttrs (builtins.elem system platforms) {
  packages.kephal = kephal;

  checks = lib.optionalAttrs isLinux {
    kephal-runtime = pkgs.runCommand "kephal-runtime-check" { } ''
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

      test -x ${kephal}/bin/kephal
      test -x ${kephal}/bin/kephal-gui
      test -x "${kephal}/bin/Kephal Browser Engine/kephal-browser-engine"
      test -x "${kephal}/bin/Kephal Browser Engine/kephal-browser-engine-helper"
      test -s "${kephal}/bin/Kephal Browser Engine/libcef.so"
      test -s "${kephal}/bin/Kephal Browser Engine/resources.pak"
      test -d "${kephal}/bin/Kephal Browser Engine/locales"
      test -s ${kephal}/share/applications/kephal.desktop
      test -s ${kephal}/share/icons/hicolor/scalable/apps/kephal.svg
      grep -qx 'Exec=kephal %U' ${kephal}/share/applications/kephal.desktop
      grep -qx 'Icon=kephal' ${kephal}/share/applications/kephal.desktop
      grep -qx 'StartupWMClass=kephal' ${kephal}/share/applications/kephal.desktop

      # Clipboard helpers are exec'd by name, so they must be on the
      # wrapper's PATH.
      for helper in "${pkgs.wl-clipboard}/bin/wl-copy" "${pkgs.wl-clipboard}/bin/wl-paste" \
        "${pkgs.coreutils}/bin/cat" "${pkgs.xclip}/bin/xclip"; do
        grep -q "$(dirname "$helper")" ${kephal}/bin/kephal
      done

      version=$(${kephal}/bin/kephal --version)
      case "$version" in
        "kephal 0.2.0"*) ;;
        *)
          printf 'unexpected Kephal ZUI daemon version output:\n%s\n' "$version" >&2
          exit 1
          ;;
      esac

      touch "$out"
    '';
  };
}
