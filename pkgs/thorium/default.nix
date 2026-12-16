{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "thorium";
  sources = builtins.fromJSON (builtins.readFile ./sources.json);
  src = pkgs.fetchurl {
    url = "https://github.com/Alex313031/thorium/releases/download/${sources.tag}/${sources.asset}";
    hash = sources.hash;
  };
  meta = {
    description = "Chromium fork with performance and UI patches";
    homepage = "https://thorium.rocks/";
    license = lib.licenses.bsd3;
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
in
lib.optionalAttrs (system == "x86_64-linux") {
  packages.thorium = pkgs.stdenvNoCC.mkDerivation {
    inherit
      pname
      src
      meta
      ;
    version = sources.version;

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.dpkg
      pkgs.makeWrapper
    ];
    buildInputs = with pkgs; [
      alsa-lib
      at-spi2-atk
      at-spi2-core
      atk
      cairo
      cups
      curl
      dbus
      expat
      glib
      libdrm
      libgbm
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
    autoPatchelfIgnoreMissingDeps = [
      "libQt5Core.so.5"
      "libQt5Gui.so.5"
      "libQt5Widgets.so.5"
      "libQt6Core.so.6"
      "libQt6Gui.so.6"
      "libQt6Widgets.so.6"
    ];

    dontConfigure = true;
    dontBuild = true;

    unpackPhase = ''
      runHook preUnpack
      ${pkgs.dpkg}/bin/dpkg-deb --fsys-tarfile "$src" | tar -x --no-same-owner --no-same-permissions
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/lib/thorium"
      cp -a opt/chromium.org/thorium/. "$out/lib/thorium/"

      mkdir -p "$out/bin"
      makeWrapper "$out/lib/thorium/thorium-browser" "$out/bin/thorium" \
        --prefix LD_LIBRARY_PATH : "$out/lib/thorium:${
          lib.makeLibraryPath [
            pkgs.libglvnd
            pkgs.vulkan-loader
            pkgs.libva
            pkgs.libpulseaudio
          ]
        }" \
        --set CHROME_VERSION_EXTRA nix \
        --add-flags --ozone-platform-hint=auto

      install -Dm644 usr/share/applications/thorium-browser.desktop \
        "$out/share/applications/thorium-browser.desktop"
      substituteInPlace "$out/share/applications/thorium-browser.desktop" \
        --replace-fail 'Exec=/usr/bin/thorium-browser' "Exec=$out/bin/thorium"
      install -Dm644 "$out/lib/thorium/product_logo_256.png" \
        "$out/share/icons/hicolor/256x256/apps/thorium-browser.png"

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/thorium" --version | grep -F "${sources.version}"
      grep -q "Exec=$out/bin/thorium" "$out/share/applications/thorium-browser.desktop"
      test -s "$out/share/icons/hicolor/256x256/apps/thorium-browser.png"
      runHook postInstallCheck
    '';
  };
}
