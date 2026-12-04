{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      homepage = "https://github.com/chen08209/FlClash";
      architectures = {
        x86_64-linux = "amd64";
        aarch64-linux = "arm64";
      };
      arch = architectures.${system};
    in
    lib.mkIf (builtins.hasAttr system architectures) {
      packages.flclash = pkgs.stdenv.mkDerivation {
        pname = "flclash";
        inherit version;
        src = pkgs.fetchurl {
          url = "${homepage}/releases/download/v${version}/FlClash-${version}-linux-${arch}.deb";
          hash = hashes.${arch};
        };

        nativeBuildInputs = with pkgs; [
          autoPatchelfHook
          dpkg
          jq
          wrapGAppsHook3
        ];
        buildInputs = with pkgs; [
          gtk3
          libepoxy
          libx11
          wayland
          zlib
          stdenv.cc.cc.lib
        ];
        runtimeDependencies = with pkgs; [
          libayatana-appindicator
          libsecret
        ];

        # The privileged helper authenticates FlClashCore by its original SHA-256.
        dontStrip = true;
        dontPatchELF = true;
        dontWrapGApps = true;
        dontUnpack = true;

        installPhase = ''
          runHook preInstall
          dpkg-deb --extract "$src" .
          mkdir -p "$out/libexec/flclash" "$out/bin"
          cp -R opt/FlClash/. "$out/libexec/flclash/"
          ln -s "$out/libexec/flclash/FlClash" "$out/bin/FlClash"
          ln -s "$out/libexec/flclash/FlClashCore" "$out/bin/FlClashCore"
          ln -s "$out/libexec/flclash/FlClashHelperService" "$out/bin/FlClashHelperService"
          cp -R usr/share "$out/share"
          mv "$out/share/applications/"{FlClash,com.follow.clash}.desktop
          runHook postInstall
        '';

        preFixup = ''
          addAutoPatchelfSearchPath "$out/libexec/flclash/lib"
          addAutoPatchelfSearchPath "${pkgs.jre21_minimal}/lib"
        '';

        postFixup = ''
          wrapProgram "$out/libexec/flclash/FlClash" "''${gappsWrapperArgs[@]}" \
            --prefix LD_LIBRARY_PATH : "$out/libexec/flclash/lib"
        '';

        doInstallCheck = true;
        installCheckPhase = ''
          runHook preInstallCheck
          bundle="$out/libexec/flclash"
          for executable in FlClash FlClashCore FlClashHelperService; do
            test -x "$out/bin/$executable"
          done
          printf '%s  %s\n' "$(jq -er .coreSha256 "$bundle/manifest.json")" \
            "$bundle/FlClashCore" | sha256sum --check
          runHook postInstallCheck
        '';

        meta = {
          description = "Cross-platform Clash Meta proxy client";
          inherit homepage;
          license = lib.licenses.gpl3Plus;
          mainProgram = "FlClash";
          platforms = builtins.attrNames architectures;
          sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
        };
      };
    };
}
