{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  pname = "miyu";
  inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
  artifacts = {
    x86_64-linux = "miyu-agent-desktop-${version}-linux-x86_64.deb";
    aarch64-linux = "miyu-agent-desktop-${version}-linux-aarch64.deb";
  };
  src = pkgs.fetchurl {
    url = "https://github.com/miyu-agent/miyu/releases/download/v${version}/${artifacts.${system}}";
    hash = hashes.${system};
  };
  meta = {
    description = "Agent harness with a web interface and a system tray";
    homepage = "https://github.com/miyu-agent/miyu";
    license = lib.licenses.agpl3Only;
    platforms = builtins.attrNames artifacts;
    mainProgram = pname;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
in
lib.optionalAttrs (builtins.hasAttr system artifacts) {
  packages.miyu = pkgs.stdenvNoCC.mkDerivation {
    inherit
      pname
      version
      src
      meta
      ;

    nativeBuildInputs = [
      pkgs.dpkg
      pkgs.autoPatchelfHook
      pkgs.makeWrapper
      pkgs.wrapGAppsHook3
    ];
    buildInputs = [
      pkgs.gtk3
      pkgs.gdk-pixbuf
      pkgs.glib
      pkgs.stdenv.cc.cc.lib
    ];

    # The tray applet links GTK 3 and loads GSettings schemas and pixbuf
    # loaders at runtime; wrapGAppsHook3 supplies that environment.
    makeWrapperArgs = [
      "--prefix XDG_DATA_DIRS : \"$out/share\""
      "--set MIYU_PROGRAM \"$out/bin/miyu\""
    ];

    installPhase = ''
      runHook preInstall

      mkdir -p "$out"
      dpkg-deb --extract "$src" unpacked
      cp -a unpacked/usr/. "$out/"

      # The DEB launcher is an absolute symlink into /usr; the core lives
      # in lib/miyu so that it finds its resources relative to itself.
      unlink "$out/bin/miyu"
      makeWrapper "$out/lib/miyu/miyu" "$out/bin/miyu" \
        --prefix XDG_DATA_DIRS : "$out/share"

      substituteInPlace "$out/share/applications/miyu-applet.desktop" \
        --replace-fail 'Exec=miyu-applet' "Exec=$out/bin/miyu-applet"

      runHook postInstall
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      "$out/bin/miyu" --version | grep -F "${version}"
      test -x "$out/bin/miyu-applet"
      test -f "$out/share/miyu/packages/webui/package.toml"
      grep -F "Exec=$out/bin/miyu-applet" "$out/share/applications/miyu-applet.desktop"
      test -s "$out/share/icons/hicolor/256x256/apps/miyu-applet.png"
      runHook postInstallCheck
    '';
  };
}
