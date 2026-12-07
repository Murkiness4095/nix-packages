{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (builtins.fromJSON (builtins.readFile ./sources.json)) version hashes;
      pname = "hyprism";
      sources = {
        x86_64-linux = {
          artifact = "Hyprism-linux-x64-${version}.AppImage";
          hash = hashes.appimage;
        };
        aarch64-darwin = {
          artifact = "Hyprism-mac-arm64-${version}.dmg";
          hash = hashes.dmg;
        };
      };
      src = pkgs.fetchurl {
        url = "https://github.com/hyprismteam/HyPrism/releases/download/v${version}/${sources.${system}.artifact}";
        inherit (sources.${system}) hash;
      };

      appimageContents = pkgs.appimageTools.extract {
        inherit pname version src;
      };

      bwrap = pkgs.bubblewrap;
      coreutils = pkgs.coreutils;
      bash = pkgs.bash;
      zenity = pkgs.zenity;
      cacert = pkgs.cacert;
    in
    lib.mkIf (builtins.hasAttr system sources) {
      packages.hyprism = pkgs.stdenvNoCC.mkDerivation {
        inherit pname version;

        dontUnpack = true;
        nativeBuildInputs = lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
          pkgs.file
        ];
        # Preserve the signed macOS application bundle.
        dontFixup = pkgs.stdenv.hostPlatform.isDarwin;
        passthru.src = src;

        installPhase =
          if pkgs.stdenv.hostPlatform.isDarwin then
            ''
              runHook preInstall

              # Extract through the read-only image and copy with ditto so the
              # upstream bundle keeps the metadata its code signature covers.
              mount=$(mktemp -d "$TMPDIR/hyprism-dmg.XXXXXX")
              hdiutil attach -readonly -nobrowse -mountpoint "$mount" ${src} >/dev/null
              trap 'hdiutil detach "$mount" >/dev/null 2>&1 || true; rmdir "$mount"' EXIT

              mkdir -p "$out/Applications" "$out/bin"
              ditto "$mount/Hyprism Launcher.app" "$out/Applications/Hyprism Launcher.app"
              chmod +x "$out/Applications/Hyprism Launcher.app/Contents/MacOS/Hyprism Launcher"
              ln -s "$out/Applications/Hyprism Launcher.app/Contents/MacOS/Hyprism Launcher" "$out/bin/hyprism"

              runHook postInstall
            ''
          else
            ''
              runHook preInstall

              mkdir -p $out/lib/hyprism
              cp -r ${appimageContents}/usr/lib/hyprism/. $out/lib/hyprism/

              # The game invokes /bin/chmod on NixOS.
              mkdir -p $out/lib/hyprism-bin
              ${coreutils}/bin/cp -s ${coreutils}/bin/* $out/lib/hyprism-bin/
              ${coreutils}/bin/ln -sf ${bash}/bin/bash $out/lib/hyprism-bin/sh
              ${coreutils}/bin/ln -sf ${bash}/bin/bash $out/lib/hyprism-bin/bash

              mkdir -p $out/bin
              cp ${pkgs.writeShellScript "hyprism-launcher" ''
                export PATH="${zenity}/bin:$PATH"
                export SSL_CERT_FILE="${cacert}/etc/ssl/certs/ca-bundle.crt"
                export SSL_CERT_DIR="${cacert}/etc/ssl/certs"
                # .NET loads ICU and OpenSSL at runtime.
                export LD_LIBRARY_PATH="${
                  lib.makeLibraryPath [
                    pkgs.icu
                    pkgs.openssl
                  ]
                }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
                # Resolve the host font configuration before entering the namespace.
                export FONTCONFIG_PATH="''${FONTCONFIG_PATH:-$(${coreutils}/bin/readlink -f /etc/fonts)}"
                export FONTCONFIG_FILE="''${FONTCONFIG_FILE:-$FONTCONFIG_PATH/fonts.conf}"

                # Conventional Linux installations already provide the required /bin/chmod.
                if [ -x /bin/chmod ]; then
                  exec "@out@/lib/hyprism/Hyprism Launcher" "$@"
                fi

                mounts=()
                for dir in / /dev /proc /run /sys /tmp /home /nix /boot /mnt /var /srv /media /etc; do
                  [ -d "$dir" ] || continue
                  case "$dir" in
                    /dev) mounts+=(--dev-bind /dev /dev) ;;
                    /proc) mounts+=(--proc /proc) ;;
                    *) mounts+=(--bind "$dir" "$dir") ;;
                  esac
                done
                [ -d /opt ] && mounts+=(--bind-try /opt /opt)

                exec ${bwrap}/bin/bwrap \
                  "''${mounts[@]}" \
                  --ro-bind "@out@/lib/hyprism-bin" /bin \
                  -- \
                  "@out@/lib/hyprism/Hyprism Launcher" \
                  "$@"
              ''} $out/bin/hyprism
              chmod +x $out/bin/hyprism
              substituteInPlace $out/bin/hyprism --replace-fail "@out@" "$out"

              mkdir -p $out/share/applications $out/share/icons/hicolor/scalable/apps
              cp ${appimageContents}/io.github.hyprismteam.Hyprism.desktop $out/share/applications/io.github.hyprismteam.Hyprism.desktop
              cp ${appimageContents}/io.github.hyprismteam.Hyprism.svg $out/share/icons/hicolor/scalable/apps/io.github.hyprismteam.Hyprism.svg

              substituteInPlace $out/share/applications/io.github.hyprismteam.Hyprism.desktop \
                --replace-fail 'Exec=hyprism' "Exec=$out/bin/hyprism"

              runHook postInstall
            '';

        doInstallCheck = true;
        installCheckPhase =
          if pkgs.stdenv.hostPlatform.isDarwin then
            ''
              runHook preInstallCheck
              test -x "$out/bin/hyprism"
              bundle="$out/Applications/Hyprism Launcher.app"
              test -s "$bundle/Contents/Info.plist"
              file "$bundle/Contents/MacOS/Hyprism Launcher" | grep -F 'Mach-O 64-bit arm64'
              runHook postInstallCheck
            ''
          else
            ''
              runHook preInstallCheck
              test -x "$out/bin/hyprism"
              test -x "$out/lib/hyprism/Hyprism Launcher"
              test -x "$out/lib/hyprism-bin/chmod"
              desktop="$out/share/applications/io.github.hyprismteam.Hyprism.desktop"
              grep -Fx "Exec=$out/bin/hyprism" "$desktop"
              grep -Fx 'Icon=io.github.hyprismteam.Hyprism' "$desktop"
              test -s "$out/share/icons/hicolor/scalable/apps/io.github.hyprismteam.Hyprism.svg"
              runHook postInstallCheck
            '';

        meta = with pkgs.lib; {
          description = "A multiplatform Hytale launcher with mod manager";
          homepage = "https://github.com/hyprismteam/HyPrism";
          license = licenses.gpl3Only;
          maintainers = [ ];
          platforms = builtins.attrNames sources;
          mainProgram = "hyprism";
          sourceProvenance = with sourceTypes; [ binaryNativeCode ];
        };
      };
    };
}
