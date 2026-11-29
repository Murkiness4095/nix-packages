{ lib, ... }:
let
  version = "19.3.0";
  assets = {
    x86_64-linux = {
      name = "omp-linux-x64";
      hash = "sha256-QmwIEhI30wCRKuhjWbw9XFb+tS4LiyFZ1+x4JGj67ZY=";
    };
    aarch64-linux = {
      name = "omp-linux-arm64";
      hash = "sha256-TNSKAlpVZz6pPZ0EFpfu1S2IBYIqhWtQuOfQJh7Yp6U=";
    };
    aarch64-darwin = {
      name = "omp-darwin-arm64";
      hash = "sha256-QnLr+1AZiZnF3ON4n0MdaA175Tyngqvj0I2o4YY2bYM=";
    };
  };
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (builtins.hasAttr system assets) {
      packages.oh-my-pi = pkgs.stdenvNoCC.mkDerivation {
        pname = "oh-my-pi";
        inherit version;
        src = pkgs.fetchurl {
          url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/${assets.${system}.name}";
          inherit (assets.${system}) hash;
        };

        dontUnpack = true;
        dontFixup = true;
        nativeBuildInputs = lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.patchelf;
        installPhase = ''
          runHook preInstall
          install -Dm755 "$src" "$out/bin/omp"
          ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
            # Preserve the embedded Bun payload while setting the Linux loader.
            patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} \
              --set-rpath ${
                lib.makeLibraryPath [
                  pkgs.glibc
                  pkgs.stdenv.cc.cc.lib
                ]
              } "$out/bin/omp"
          ''}
          runHook postInstall
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          HOME="$TMPDIR" "$out/bin/omp" --version | grep -F '${version}'
          runHook postInstallCheck
        '';

        meta = {
          description = "Oh My Pi coding agent CLI";
          homepage = "https://github.com/can1357/oh-my-pi";
          license = lib.licenses.mit;
          mainProgram = "omp";
          platforms = builtins.attrNames assets;
          sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
          maintainers = [ ];
        };
      };
    };
}
