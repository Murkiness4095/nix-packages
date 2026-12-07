{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      assets = {
        x86_64-linux = {
          name = "omp-linux-x64";
          hash = hashes.omp-linux-x64;
        };
        aarch64-linux = {
          name = "omp-linux-arm64";
          hash = hashes.omp-linux-arm64;
        };
        aarch64-darwin = {
          name = "omp-darwin-arm64";
          hash = hashes.omp-darwin-arm64;
        };
      };
    in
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
        installPhase = ''
          runHook preInstall
          ${
            if pkgs.stdenv.hostPlatform.isLinux then
              ''
                  # Rewriting the ELF binary corrupts its embedded Bun payload.
                  install -Dm755 "$src" "$out/libexec/omp"
                  mkdir -p "$out/bin"
                  cat > "$out/bin/omp" <<EOF
                #!${pkgs.runtimeShell}
                exec "${pkgs.stdenv.cc.bintools.dynamicLinker}" --library-path "${
                  lib.makeLibraryPath [
                    pkgs.glibc
                    pkgs.stdenv.cc.cc.lib
                  ]
                }" "$out/libexec/omp" "\$@"
                EOF
                  chmod +x "$out/bin/omp"
              ''
            else
              ''
                install -Dm755 "$src" "$out/bin/omp"
              ''
          }
          runHook postInstall
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          versionOutput=$(HOME="$TMPDIR" "$out/bin/omp" --version)
          echo "$versionOutput"
          echo "$versionOutput" | grep -F '${version}'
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
