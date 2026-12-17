{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  release = import ../lib/mk-binary-release.nix {
    inherit lib pkgs system;
    pname = "cc-switch";
    sourcesFile = ./sources.json;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
    meta = {
      description = "All-in-one assistant for Claude Code, Codex and Gemini CLI";
      homepage = "https://github.com/farion1231/cc-switch";
      license = lib.licenses.mit;
      mainProgram = "cc-switch";
    };
  };
  inherit (release)
    pname
    version
    src
    meta
    ;

  appimageContents = pkgs.appimageTools.extract {
    inherit pname version src;
  };
in
lib.optionalAttrs release.enabled {
  packages.${pname} =
    if pkgs.stdenv.hostPlatform.isDarwin then
      pkgs.stdenv.mkDerivation {
        inherit
          pname
          version
          src
          meta
          ;

        dontUnpack = true;
        nativeBuildInputs = [ pkgs._7zz ];

        # Preserve the signed and notarized macOS application bundle.
        dontFixup = true;

        installPhase = ''
          runHook preInstall

          7zz x -bd -o"dmg" ${src}
          mkdir -p $out/Applications $out/bin
          cp -R "dmg/CC Switch/CC Switch.app" "$out/Applications/CC Switch.app"
          chmod +x "$out/Applications/CC Switch.app/Contents/MacOS/cc-switch"
          ln -s "$out/Applications/CC Switch.app/Contents/MacOS/cc-switch" $out/bin/cc-switch

          runHook postInstall
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          test -x "$out/bin/cc-switch"
          bundle="$out/Applications/CC Switch.app"
          test -s "$bundle/Contents/Info.plist"
          runHook postInstallCheck
        '';
      }
    else
      pkgs.appimageTools.wrapAppImage {
        inherit pname version meta;
        contents = appimageContents;
        extraInstallCommands = ''
          install -m 444 -D ${appimageContents}/cc-switch.desktop \
            $out/share/applications/cc-switch.desktop
          install -m 444 -D ${appimageContents}/usr/share/icons/hicolor/128x128/apps/cc-switch.png \
            $out/share/icons/hicolor/128x128/apps/cc-switch.png
          install -m 444 -D ${appimageContents}/usr/share/icons/hicolor/256x256@2/apps/cc-switch.png \
            $out/share/icons/hicolor/256x256@2/apps/cc-switch.png
          install -m 444 -D ${appimageContents}/usr/share/icons/hicolor/32x32/apps/cc-switch.png \
            $out/share/icons/hicolor/32x32/apps/cc-switch.png
        '';
      };
}
