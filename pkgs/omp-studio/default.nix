{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      pname = "omp-studio";
      version = "0.2.12";
      homepage = "https://github.com/the-snowpear/omp-studio";
      baseUrl = "${homepage}/releases/download/v${version}";
      hashes = {
        appimage = "sha256-phb8xH6EdV3/pDOaikF24GjFyeZ6zX6x1u1te/VMX1M=";
        dmg = "sha256-bu5sHe274nHoc4oWm6q73bTOHCXEbYlhyDF9YA5bwDI=";
      };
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
          mkdir -p "$out/share/icons"
          cp -r ${appimageContents}/usr/share/icons/hicolor "$out/share/icons/"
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
      };
    in
    lib.mkIf (builtins.hasAttr system assets) {
      packages.${pname} = if pkgs.stdenv.hostPlatform.isDarwin then darwinPackage else linuxPackage;
    };
}
