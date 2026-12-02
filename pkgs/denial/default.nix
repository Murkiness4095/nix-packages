{
  inputs,
  lib,
  ...
}:
let
  version = "0.6.12";
  assets = {
    x86_64-linux = {
      arch = "x86_64";
      shell = "243104479f343f1b95dee5d9198283245f01119411591daeac88dbc066e34fab";
      engine = "9fe1aad097177f6be27f6c4d31e85cb8d30d5cfd303f17b48998201506ca30d4";
    };
    aarch64-linux = {
      arch = "aarch64";
      shell = "fc5ebb064b1593586b86e368ec339473f4eb77483ee33f453e75344fed287b0e";
      engine = "fd4bb6e9e79a64c845d99590a0a36f6a46cd5675b196a1e759d2386b6c183f13";
    };
  };
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (builtins.hasAttr system assets) (
      let
        source = /. + builtins.unsafeDiscardStringContext inputs.denial-source.outPath;
        asset = assets.${system};
        release =
          name: sha256:
          pkgs.fetchurl {
            url = "https://github.com/denialwm/denial/releases/download/v${version}/${name}-1-${asset.arch}.pkg.tar.zst";
            inherit sha256;
          };
        shell = release "denial-${version}" asset.shell;
        engine = release "denial-flutter-engine-1.${version}" asset.engine;
        compositor =
          (pkgs.callPackage (source + "/nix/compositor.nix") {
            src = lib.fileset.toSource {
              root = source;
              fileset = lib.fileset.unions (
                map (name: source + "/${name}") [
                  "compositor"
                  "protocol"
                  "packaging/arch/denial-portals.conf"
                  "packaging/arch/denial.portal"
                  "packages/denial_flutter_sdk/assets/cursors/bibata_modern_ice"
                ]
              );
            };
            inherit version;
            buildIdentity = version;
          }).overrideAttrs
            (
              old:
              {
                meta = old.meta // {
                  platforms = builtins.attrNames assets;
                };
              }
              // lib.optionalAttrs (system == "aarch64-linux") {
                patches = (old.patches or [ ]) ++ [ ./0001-use-standard-orientation-sensor.patch ];
                patchFlags = [ "-p2" ];
                nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ pkgs.dbus ];
                postPatch = (old.postPatch or "") + ''
                  substituteInPlace src/bin/deniald/orientation_sensor_dbus_tests.rs \
                    --replace-fail '"--session"' '"--config-file=${pkgs.dbus.out}/share/dbus-1/session.conf"'
                '';
              }
            );
      in
      {
        packages.denial = pkgs.stdenvNoCC.mkDerivation {
          pname = "denial";
          inherit version;
          srcs = [
            shell
            engine
          ];
          sourceRoot = ".";
          nativeBuildInputs = with pkgs; [
            autoPatchelfHook
            makeWrapper
            zstd
          ];
          buildInputs = with pkgs; [
            fontconfig
            glib
            libglvnd
            libxkbcommon
            polkit
            stdenv.cc.cc.lib
            wayland
          ];

          # Build the compositor and its native helpers with nixpkgs. Reuse
          # the matching upstream application bundles until ARM AOT is packaged.
          installPhase = ''
            runHook preInstall
            mkdir -p "$out"
            cp -a usr/. "$out/"
            cp -a etc "$out/"
            for program in deniald denialctl denial-portal; do
              install -m755 ${compositor}/bin/"$program" "$out/bin/$program"
            done
            substituteInPlace "$out/lib/systemd/system-sleep/denial-suspend-mode" \
              --replace-fail 'command -v loginctl' 'test -x ${pkgs.systemd}/bin/loginctl' \
              --replace-fail 'loginctl list-sessions' '${pkgs.systemd}/bin/loginctl list-sessions' \
              --replace-fail 'loginctl show-session' '${pkgs.systemd}/bin/loginctl show-session' \
              --replace-fail 'loginctl show-user' '${pkgs.systemd}/bin/loginctl show-user' \
              --replace-fail "sed 's/\[//g; s/\]//g'" "${pkgs.gnused}/bin/sed 's/\[//g; s/\]//g'" \
              --replace-fail 'logger -t denial-suspend-mode' '${pkgs.util-linux}/bin/logger -t denial-suspend-mode'
            rm "$out/bin/denial-settings"
            ln -s ../lib/denial-apps/settings "$out/bin/denial-settings"
            for file in \
              "$out/share/wayland-sessions/denial.desktop" \
              "$out/share/dbus-1/services/org.freedesktop.impl.portal.desktop.denial.service" \
              "$out/lib/systemd/user/"*.service \
              "$out/share/applications/"*.desktop; do
              substituteInPlace "$file" --replace-quiet /usr/bin/ "$out/bin/" \
                --replace-quiet /usr/lib/denial-apps/ "$out/lib/denial-apps/"
            done
            wrapProgram "$out/bin/denial-portal" \
              --add-flags "--dialog $out/lib/denial-apps/polkit"
            for application in settings polkit; do
              wrapProgram "$out/lib/denial-apps/$application" \
              --prefix LD_LIBRARY_PATH : ${
                lib.makeLibraryPath [
                  pkgs.fontconfig
                  pkgs.vulkan-loader
                  pkgs.wayland
                ]
              }
            done
            wrapProgram "$out/bin/denial-session" \
              --prefix PATH : ${
                lib.makeBinPath [
                  pkgs.coreutils
                  pkgs.systemd
                  pkgs.xwayland
                ]
              }${
                lib.optionalString (system == "aarch64-linux") (
                  " "
                  + ''
                    \
                    --run '
                      # Flutter Vulkan crashes in Turnip on Xiaomi sheng during startup.
                      if [[ -r /proc/device-tree/compatible && ! -v DENIAL_NO_VULKAN ]]; then
                        while IFS= read -r -d "" compatible; do
                          if [[ "$compatible" == xiaomi,sheng ]]; then
                            export DENIAL_NO_VULKAN=1
                            break
                          fi
                        done < /proc/device-tree/compatible
                      fi
                    '
                  ''
                )
              }
            runHook postInstall
          '';

          dontStrip = true;
          dontPatchELF = true;
          dontAutoPatchelf = true;
          passthru.providedSessions = [ "denial" ];
          postFixup = ''
            autoPatchelf "$out/lib/denial" "$out/lib/denial-apps"
          '';
          doInstallCheck = true;
          installCheckPhase = ''
            runHook preInstallCheck
            test -x "$out/bin/deniald"
            test -x "$out/bin/denial-settings"
            test -x "$out/bin/denial-polkit-agent"
            "$out/bin/denial-portal" --help
            test -s "$out/lib/denial/flutter/lib/libflutter_engine.so"
            test -s "$out/lib/denial/flutter/lib/libapp.so"
            test -s "$out/lib/denial/flutter/data/icudtl.dat"
            runHook postInstallCheck
          '';
          meta = {
            description = "Flutter-native Wayland compositor";
            homepage = "https://github.com/denialwm/denial";
            license = lib.licenses.gpl3Plus;
            sourceProvenance = with lib.sourceTypes; [
              fromSource
              binaryNativeCode
            ];
            mainProgram = "denial-session";
            platforms = builtins.attrNames assets;
            maintainers = [ ];
          };
        };
      }
    );

}
