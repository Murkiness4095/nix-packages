{ inputs, lib, ... }:
{
  perSystem =
    { system, ... }:
    let
      pkgs = import inputs.nixpkgs { inherit system; };
      pname = "omp-studio";
      version = "0.2.12";
      homepage = "https://github.com/the-snowpear/omp-studio";
      baseUrl = "${homepage}/releases/download/v${version}";
      hashes = {
        appimage = "sha256-phb8xH6EdV3/pDOaikF24GjFyeZ6zX6x1u1te/VMX1M=";
        dmg = "sha256-bu5sHe274nHoc4oWm6q73bTOHCXEbYlhyDF9YA5bwDI=";
      };

      meta = {
        description = "Desktop workspace for the oh-my-pi coding agent";
        inherit homepage;
        license = lib.licenses.mit;
        sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
        mainProgram = pname;
        platforms = [
          "x86_64-linux"
          "aarch64-darwin"
        ];
        maintainers = [ ];
      };

      appimage = pkgs.fetchurl {
        url = "${baseUrl}/OMP-Studio-${version}-linux-x64.AppImage";
        hash = hashes.appimage;
      };
      appimageContents = pkgs.appimageTools.extract {
        inherit pname version;
        src = appimage;
      };

      linuxPackage = pkgs.appimageTools.wrapType2 {
        inherit pname version meta;
        src = appimage;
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
        inherit pname version meta;
        src = pkgs.fetchurl {
          url = "${baseUrl}/OMP-Studio-${version}-macos-arm64.dmg";
          hash = hashes.dmg;
        };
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
    lib.mkIf (builtins.elem system meta.platforms) {
      packages.omp-studio = if pkgs.stdenv.hostPlatform.isDarwin then darwinPackage else linuxPackage;
    };
}
