{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      pname = "omp-studio";
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      homepage = "https://github.com/the-snowpear/omp-studio";
      baseUrl = "${homepage}/releases/download/v${version}";
      assets = {
        x86_64-linux = {
          name = "OMP-Studio-${version}-linux-x64.AppImage";
          hash = hashes.appimage;
        };
        aarch64-darwin = {
          name = "OMP-Studio-${version}-macos-arm64.dmg";
          hash = hashes.dmg;
        };
      };
      asset = assets.${system};
      src = pkgs.fetchurl {
        url = "${baseUrl}/${asset.name}";
        inherit (asset) hash;
      };

      meta = {
        description = "Desktop workspace for the oh-my-pi coding agent";
        inherit homepage;
        license = lib.licenses.mit;
        sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
        mainProgram = pname;
        platforms = builtins.attrNames assets;
        maintainers = [ ];
      };

      appimageContents = pkgs.appimageTools.extract {
        inherit pname version src;
      };

      linuxPackage = pkgs.appimageTools.wrapType2 {
        inherit
          pname
          version
          meta
          src
          ;
        extraInstallCommands = ''
          install -Dm644 ${appimageContents}/omp-studio.desktop \
            "$out/share/applications/omp-studio.desktop"
          substituteInPlace "$out/share/applications/omp-studio.desktop" \
            --replace-fail 'Exec=AppRun %U' 'Exec=omp-studio %U'
          # The AppImage only ships a 1024px icon, a size hicolor does not index.
          iconDir="$out/share/icons/hicolor/256x256/apps"
          mkdir -p "$iconDir"
          ${lib.getExe pkgs.imagemagick} ${appimageContents}/.DirIcon \
            -resize 256x256 "$iconDir/omp-studio.png"
          grep -Fx 'Icon=omp-studio' "$out/share/applications/omp-studio.desktop"
          test -s "$iconDir/omp-studio.png"
        '';
      };

      darwinPackage = pkgs.stdenvNoCC.mkDerivation {
        inherit
          pname
          version
          meta
          src
          ;
        nativeBuildInputs = [
          pkgs.file
          pkgs.makeWrapper
          pkgs.undmg
        ];
        sourceRoot = ".";
        dontFixup = true;
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/Applications" "$out/bin"
          cp -R "OMP Studio.app" "$out/Applications/"
          makeWrapper "$out/Applications/OMP Studio.app/Contents/MacOS/OMP Studio" "$out/bin/omp-studio"
          runHook postInstall
        '';
        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          test -x "$out/bin/omp-studio"
          bundle="$out/Applications/OMP Studio.app"
          test -s "$bundle/Contents/Info.plist"
          file "$bundle/Contents/MacOS/OMP Studio" | grep -F 'arm64'
          runHook postInstallCheck
        '';
      };
    in
    lib.mkIf (builtins.hasAttr system assets) {
      packages.${pname} = if pkgs.stdenv.hostPlatform.isDarwin then darwinPackage else linuxPackage;
    };
}
