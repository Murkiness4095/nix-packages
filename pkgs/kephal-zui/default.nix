{
  lib,
  pkgs,
  inputs,
  self ? null,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  version = "0-unstable-2026-12-09";
  rev = "2002d81909f3c5f8e188541a5472f25160ebbec1";
  platforms = [ "x86_64-linux" ];
  isLinux = pkgs.stdenv.hostPlatform.isLinux;

  src = pkgs.fetchFromGitHub {
    owner = "Viking602";
    repo = "Kephal";
    inherit rev;
    hash = "sha256-kkpR5cbdEG0G5Vko59kPUkKAOzSIhVm+kdAewWKXlaE=";
  };

  # feat/zui-gui pins this release in gui/build.zig.zon. Zig's package manager
  # reads the archive from its global cache, so Nix provides it without network.
  zuiSrc = pkgs.fetchurl {
    url = "https://github.com/bintis/zui/releases/download/v0.1.2/zui-0.1.2.tar.gz";
    hash = "sha256-FbU71BueriMC8pHZHjN4ggMaVQBl/0N7hMRnPVIyFyc=";
  };
  zuiCacheName = "zui-0.1.2-lz4cWg_xBgDAeL_AJpaTCToS5zYT9FDR2eWo7lykMZAq.tar.gz";

  guiBuildInputs = with pkgs; [
    fontconfig
    freetype
    harfbuzz
    libX11
    libxkbcommon
    vulkan-loader
    wayland
  ];

  # The ZUI GUI loads graphics and windowing libraries dynamically.
  guiRuntimeLibraries = with pkgs; [
    fontconfig
    freetype
    harfbuzz
    libX11
    libxkbcommon
    vulkan-loader
    wayland
  ];

  # Direct shared-object dependencies of the Spotify CEF 158 runtime.
  cefRuntimeLibraries = with pkgs; [
    cups
    dbus
    expat
    libXcomposite
    libXdamage
    libXext
    libXfixes
    libXrandr
    libgbm
    libxcb
    nspr
    nss
    stdenv.cc.cc.lib
    udev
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
  ];

  runtimeTools = with pkgs; [
    bash
    curl
    xdg-utils
  ];

  desktopItem = pkgs.makeDesktopItem {
    name = "kephal-zui";
    desktopName = "Kephal ZUI (Experimental)";
    comment = "Experimental Zig and Vulkan desktop for the Kephal multi-agent workbench";
    exec = "kephal-zui %U";
    icon = "kephal-zui";
    categories = [ "Development" ];
    startupWMClass = "kephal";
  };

  backend = pkgs.buildGoModule {
    pname = "kephal-zui-backend";
    inherit version src;
    modRoot = "backend";
    vendorHash = "sha256-75ieKH+kbQJhCTRqDFqZkYwFMp7RikRyr/P3AgZ/mfA=";
    subPackages = [ "cmd/kephal" ];
    # CEF's Linux zygote fails to boot from the Go host, and the engine is
    # already unsandboxed. Keep the stable package's tested workaround.
    patches = [ ../kephal/cef-no-zygote.patch ];
    env.CGO_ENABLED = 0;
    env.GOWORK = "off";
    doCheck = false;

    postPatch = ''
      # The CUA installer hardcodes /bin/bash, which does not exist on NixOS.
      substituteInPlace backend/internal/cua/installer.go \
        --replace-fail '/bin/bash' 'bash'
    '';

    meta = {
      description = "Kephal daemon and CLI for the experimental ZUI desktop";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal";
      platforms = platforms;
    };
  };

  gui = pkgs.stdenv.mkDerivation {
    pname = "kephal-gui";
    inherit version src;

    nativeBuildInputs = with pkgs; [
      pkg-config
      vulkan-headers
      wayland-protocols
      zig
    ];
    buildInputs = guiBuildInputs;
    patches = [ ./lossy-utf8.patch ];

    zigBuildFlags = [
      "-Dfreetype-prefix=${lib.getDev pkgs.freetype}"
      "-Dharfbuzz-prefix=${lib.getDev pkgs.harfbuzz}"
    ];

    preBuild = ''
      mkdir -p "$ZIG_GLOBAL_CACHE_DIR/p"
      cp ${zuiSrc} "$ZIG_GLOBAL_CACHE_DIR/p/${zuiCacheName}"
      export ZUI_VULKAN_INCLUDE="${pkgs.vulkan-headers}/include"
      cd gui
    '';

    enableParallelBuilding = true;
    # The upstream suite includes live GPU, display and Go-daemon tests.
    doCheck = false;

    meta = {
      description = "Pure-Zig Vulkan GUI for Kephal";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal-gui";
      platforms = platforms;
    };
  };

  kephal-zui = pkgs.stdenv.mkDerivation {
    pname = "kephal-zui";
    inherit version;

    nativeBuildInputs = [ pkgs.makeWrapper ];
    buildInputs = runtimeLibraries;
    dontUnpack = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/bin" "$out/libexec" \
        "$out/share/applications" \
        "$out/share/icons/hicolor/scalable/apps"

      ln -s ${backend}/bin/kephal "$out/libexec/kephal"

      makeWrapper ${gui}/bin/kephal-gui "$out/bin/kephal-zui" \
        --add-flags "--daemon-exe $out/libexec/kephal" \
        --prefix PATH : ${lib.makeBinPath runtimeTools} \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibraries}

      install -Dm644 ${src}/assets/brand/mark-color-ondark.svg \
        "$out/share/icons/hicolor/scalable/apps/kephal-zui.svg"
      install -Dm644 ${desktopItem}/share/applications/kephal-zui.desktop \
        "$out/share/applications/kephal-zui.desktop"

      runHook postInstall
    '';

    passthru = {
      inherit backend gui;
      runtimeLibraries = runtimeLibraries;
    };

    meta = {
      description = "Experimental ZUI and Vulkan desktop for the Kephal multi-agent workbench";
      homepage = "https://github.com/Viking602/Kephal";
      license = lib.licenses.mit;
      mainProgram = "kephal-zui";
      sourceProvenance = with lib.sourceTypes; [ fromSource ];
      platforms = platforms;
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

      test -x ${gui}/bin/kephal-gui
      test -x ${backend}/bin/kephal
      test -x ${kephal-zui}/bin/kephal-zui
      test -x ${kephal-zui}/libexec/kephal
      test -s ${kephal-zui}/share/applications/kephal-zui.desktop
      test -s ${kephal-zui}/share/icons/hicolor/scalable/apps/kephal-zui.svg
      grep -qx 'Exec=kephal-zui %U' ${kephal-zui}/share/applications/kephal-zui.desktop
      grep -qx 'Icon=kephal-zui' ${kephal-zui}/share/applications/kephal-zui.desktop
      grep -qx 'StartupWMClass=kephal' ${kephal-zui}/share/applications/kephal-zui.desktop

      output=$(${kephal-zui}/libexec/kephal --help 2>&1)
      case "$output" in
        *"Usage of gui:"*) ;;
        *)
          printf 'unexpected Kephal ZUI daemon --help output:\n%s\n' "$output" >&2
          exit 1
          ;;
      esac

      touch "$out"
    '';
  };
}
