{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "helium";
  sources = builtins.fromJSON (builtins.readFile ./sources.json);
  archives = {
    x86_64-linux = {
      repo = "helium-linux";
      asset = "helium-${sources.version}-x86_64_linux.tar.xz";
    };
    aarch64-linux = {
      repo = "helium-linux";
      asset = "helium-${sources.version}-arm64_linux.tar.xz";
    };
    aarch64-darwin = {
      repo = "helium-macos";
      asset = "helium_${sources.version}_arm64-macos.dmg";
    };
  };
  source = archives.${system} or null;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  src = pkgs.fetchurl {
    url = "https://github.com/imputnet/${source.repo}/releases/download/${sources.version}/${source.asset}";
    hash = sources.hashes.${system};
  };
  meta = {
    description = "Privacy-focused web browser built on ungoogled-chromium";
    homepage = "https://helium.computer/";
    license = lib.licenses.gpl3Only;
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };

  helium =
    if isLinux then
      pkgs.stdenvNoCC.mkDerivation {
        inherit
          pname
          src
          meta
          ;
        version = sources.version;

        nativeBuildInputs = [
          pkgs.autoPatchelfHook
          pkgs.makeWrapper
        ];
        # The bundled Qt shims are optional native-dialog integration; the
        # browser runs without them and pulling in both Qt 5 and Qt 6 just for
        # these plugins is not worth the closure.
        autoPatchelfIgnoreMissingDeps = [
          "libQt5Core.so.5"
          "libQt5Gui.so.5"
          "libQt5Widgets.so.5"
          "libQt6Core.so.6"
          "libQt6Gui.so.6"
          "libQt6Widgets.so.6"
        ];
        buildInputs = with pkgs; [
          alsa-lib
          at-spi2-atk
          at-spi2-core
          atk
          cairo
          cups
          dbus
          expat
          glib
          libglvnd
          libpulseaudio
          libva
          libX11
          libXcomposite
          libXdamage
          libXext
          libXfixes
          libXrandr
          libxcb
          libxkbcommon
          mesa
          nspr
          nss
          pango
          stdenv.cc.cc.lib
          systemd
          vulkan-loader
        ];

        dontConfigure = true;
        dontBuild = true;

        installPhase = ''
          runHook preInstall

          mkdir -p "$out/lib/helium"
          cp -a . "$out/lib/helium/"

          # The shipped tree expects to find its bundled libEGL, libGLESv2 and
          # Vulkan loader next to the binary, which the tarball's wrapper
          # provides through LD_LIBRARY_PATH.
          mkdir -p "$out/bin"
          makeWrapper "$out/lib/helium/helium" "$out/bin/helium" \
            --prefix LD_LIBRARY_PATH : "$out/lib/helium:${
              lib.makeLibraryPath [
                pkgs.libglvnd
                pkgs.vulkan-loader
                pkgs.libva
                pkgs.libpulseaudio
              ]
            }" \
            --set CHROME_WRAPPER "$out/bin/helium" \
            --set CHROME_VERSION_EXTRA nix \
            --add-flags --ozone-platform-hint=auto

          install -Dm644 "$out/lib/helium/helium.desktop" \
            "$out/share/applications/helium.desktop"
          substituteInPlace "$out/share/applications/helium.desktop" \
            --replace-fail 'Exec=helium' "Exec=$out/bin/helium"
          install -Dm644 "$out/lib/helium/product_logo_256.png" \
            "$out/share/icons/hicolor/256x256/apps/helium.png"

          runHook postInstall
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          "$out/bin/helium" --version | grep -F "${sources.version}"
          grep -q "Exec=$out/bin/helium" "$out/share/applications/helium.desktop"
          test -s "$out/share/icons/hicolor/256x256/apps/helium.png"
          runHook postInstallCheck
        '';
      }
    else
      pkgs.stdenvNoCC.mkDerivation {
        inherit
          pname
          src
          meta
          ;
        version = sources.version;

        nativeBuildInputs = [
          pkgs.undmg
          pkgs.makeWrapper
        ];
        sourceRoot = ".";

        # The application bundle is signed; fixup would invalidate it.
        dontFixup = true;

        unpackPhase = ''
          runHook preUnpack
          undmg "$src"
          runHook postUnpack
        '';

        installPhase = ''
          runHook preInstall

          mkdir -p "$out/Applications" "$out/bin"
          cp -R Helium.app "$out/Applications/"
          makeWrapper "$out/Applications/Helium.app/Contents/MacOS/Helium" "$out/bin/helium"

          runHook postInstall
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          test -x "$out/bin/helium"
          test -s "$out/Applications/Helium.app/Contents/Info.plist"
          runHook postInstallCheck
        '';
      };
in
lib.optionalAttrs (source != null) {
  packages.helium = helium;
}
