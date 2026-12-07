{
  inputs,
  lib,
  self,
  ...
}:
let
  version = "0.1.0";
  release = "57";
  baseRelease = "49";
  assets = {
    x86_64-linux = {
      arch = "x86_64";
      runtime = "528a0dbac7eb4dbca5f067df65cb2bde482a945b7762dddf888273b0e3c13eda";
      image = "8959275eeb106c000ba4525253446432c02c3f8896f44d31414a9eab1a90bcf6";
      base = "aa313d072f8935c6c56732a7440a2d7bab8eb797540e30e07411ca91b95f726e";
    };
    aarch64-linux = {
      arch = "aarch64";
      runtime = "73d19c00e37755d9840ffa181eed7de8b97c5b0147b08c3256ec42078ccec89d";
      image = "24fbbffdcf6b3d50a3eef30bbe3a17b6be019275e63b9b46511ae25d83b3d348";
      base = "40712a6eb1bcc451c8c4bdd2ca5b2951f845d041c4746a4bb2a07b3259b49473";
    };
  };
in
{
  flake.lib.mkDefaultDroidloomGapps =
    system: droidloom:
    inputs.nixpkgs.legacyPackages.${system}.callPackage ./default-gapps.nix {
      inherit (self.lib) mkDroidloomGapps;
      x86Aapt = inputs.nixpkgs.legacyPackages.x86_64-linux.aapt;
    } droidloom;

  flake.lib.mkDroidloomGapps =
    {
      system,
      buildSystem ? system,
      droidloom ? self.packages.${system}.droidloom,
      ...
    }@args:
    assert lib.assertMsg (builtins.hasAttr system assets) "Unsupported Droidloom system: ${system}";
    assert lib.assertMsg (builtins.hasAttr buildSystem assets)
      "Unsupported GApps build system: ${buildSystem}";
    inputs.nixpkgs.legacyPackages.${buildSystem}.callPackage ./gapps.nix { } (
      (builtins.removeAttrs args [
        "system"
        "buildSystem"
      ])
      // {
        inherit droidloom;
        builderDroidloom = self.packages.${buildSystem}.droidloom;
      }
    );

  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (builtins.hasAttr system assets) (
      let
        source = inputs.droidloom-source;
        asset = assets.${system};
        fetchAsset =
          name: revision:
          pkgs.fetchurl {
            url = "https://github.com/denialwm/droidloom/releases/download/packages/droidloom-${name}-${version}-${revision}-${asset.arch}.pkg.tar.zst";
            sha256 = asset.${name};
          };
        runtime = fetchAsset "runtime" release;
        image = fetchAsset "image" release;
        base = fetchAsset "base" baseRelease;
        hostCrates = [
          "droidloom-supervisor"
          "droidloom-wayland"
          "droidloom-applications"
          "droidloom-audio"
          "droidloom-gpu-server"
          "droidloom-devices"
          "droidloom-doctor"
          "droidloom-package-support"
          "droidloom-gapps"
        ];
        hostTools = with pkgs; [
          android-tools
          coreutils
          e2fsprogs
          glibc.bin
          iproute2
          iptables
          nftables
          rsync
          shadow
          systemd
          gnutar
          util-linux
          zstd
        ];
        rewritePaths = ''
          sed -i \
            -e "s|/usr/lib/droidloom/current|$out/lib/droidloom/runtime|g" \
            -e "s|/usr/lib/droidloom|$out/lib/droidloom|g" \
            -e "s|/usr/share/droidloom|$out/share/droidloom|g" \
            -e "s|/usr/bin/droidloom|$out/bin/droidloom|g" \
            -e 's|/usr/bin/pkexec|/run/wrappers/bin/pkexec|g' \
            -e 's|/usr/bin/adb|${pkgs.android-tools}/bin/adb|g' \
            -e 's|/usr/bin/getent|${pkgs.getent}/bin/getent|g' \
            -e 's|/usr/bin/runuser|${pkgs.util-linux}/bin/runuser|g' \
            -e 's|/usr/bin/nsenter|${pkgs.util-linux}/bin/nsenter|g' \
            -e 's|/usr/bin/systemctl|${pkgs.systemd}/bin/systemctl|g' \
            -e 's|/usr/bin/systemd-run|${pkgs.systemd}/bin/systemd-run|g' \
            -e 's#/usr/bin/\(cat\|env\|id\|sleep\|timeout\)#${pkgs.coreutils}/bin/\1#g' \
            "$@"
        '';
      in
      {
        packages.droidloom-gapps =
          self.lib.mkDefaultDroidloomGapps system
            self.packages.${system}.droidloom;
        packages.droidloom = pkgs.rustPlatform.buildRustPackage {
          pname = "droidloom";
          version = "${version}-${release}";
          src = source;
          patches = [ ./nixos-gapps.patch ];
          cargoLock.lockFile = source + "/Cargo.lock";
          cargoBuildFlags = [
            "--bins"
          ]
          ++ lib.concatMap (name: [
            "-p"
            name
          ]) hostCrates;
          cargoTestFlags = lib.concatMap (name: [
            "-p"
            name
          ]) hostCrates;
          # Isolated PipeWire graphs still share the runner's CPU. Run tests
          # serially so competing graphs do not underrun short audio periods.
          dontUseCargoParallelTests = true;
          # These integration tests need kernel facilities outside the Nix build sandbox.
          checkFlags =
            lib.concatMap
              (name: [
                "--skip"
                name
              ])
              [
                "cgroup_delegation::tests::a_delegated_parent_gives_the_cell_memory_and_pids"
                "development::tests::physical_input_hotplug_cannot_create_nodes"
                "development::tests::stop_namespace_owner_terminates_pid1_without_waiting_on_uncaught_sigterm"
                "storage_backup::tests::walk_lists_every_entry_and_skips_sockets"
                "storage_backup::tests::walk_lists_the_password_file"
              ];

          nativeBuildInputs = with pkgs; [
            glslang
            jq
            makeWrapper
            pkg-config
            zstd
          ];
          nativeCheckInputs = with pkgs; [
            attr
            dbus
            e2fsprogs
            erofs-utils
            fakeroot
            libarchive
            pipewire
            systemd
            wireplumber
            xz
          ];
          buildInputs = with pkgs; [
            libdrm
            libgbm
            libxkbcommon
            pipewire
            wayland
            vulkan-loader
          ];

          postPatch = ''
            rewritePaths() {
              ${rewritePaths}
            }
            while IFS= read -r -d "" source; do
              rewritePaths "$source"
            done < <(find runtime graphics -path '*/tests' -prune -o -name '*.rs' -print0)
            substituteInPlace runtime/droidloom-package-support/src/main.rs \
              --replace-fail /etc/polkit-1/rules.d/49-droidloom.rules /etc/droidloom/49-droidloom.rules
            substituteInPlace runtime/droidloom-supervisor/src/adb_tests.rs \
              --replace-fail '#!/bin/sh' '#!${pkgs.runtimeShell}'
            for dbusTests in graphics/droidloom-wayland/src/{notifications,media}/tests.rs; do
              # The media suite was added after release 51.
              [[ -f "$dbusTests" ]] || continue
              substituteInPlace "$dbusTests" \
                --replace-fail '"--session", "--nofork"' \
                  '"--config-file=${pkgs.dbus}/share/dbus-1/session.conf", "--nofork"'
            done
            # Recent apksigner versions label verified signers by scheme.
            # Keep Source Stamp Signer separate from APK signer identities.
            substituteInPlace tools/droidloom-gapps/src/import.rs \
              --replace-fail 'prefix.starts_with("Signer #")' \
                'prefix.starts_with("Signer #") || matches!(*prefix, "V1 Signer:" | "V2 Signer:" | "V3 Signer:" | "V3.0 Signer:" | "V3.1 Signer:" | "V4 Signer:")'
            # The sticky bit protects root-owned store entries from replacement
            # by nixbld. Keep checking ownership and permissions below the store.
            substituteInPlace runtime/droidloom-supervisor/src/gapps.rs \
              --replace-fail 'meta.mode() & 0o022 != 0' \
                '(meta.mode() & 0o022 != 0 && !(entry == Path::new("${builtins.storeDir}") && meta.is_dir() && meta.mode() & 0o1002 == 0o1000))'
            # mkfs.erofs treats SOURCE_DATE_EPOCH as a request to clamp every
            # inode timestamp, overriding the upstream metadata-preserving flags.
            substituteInPlace tools/droidloom-gapps/src/erofs.rs \
              --replace-fail 'run(Command::new("mkfs.erofs")' \
                'run(Command::new("mkfs.erofs").env_remove("SOURCE_DATE_EPOCH")'
          '';

          # The Android partitions contain their own binaries and libraries.
          # Keep the normal fixup for host binaries but leave the guest files intact.
          postFixup = ''
            mkdir -p "$out/lib/droidloom"
            mv "$out/bin/droidloom-package-helper" "$out/lib/droidloom/"
            mkdir "$TMPDIR/droidloom-payload"
            pushd "$TMPDIR/droidloom-payload"
            tar --zstd -xf ${base} usr
            tar --zstd -xf ${image} usr
            tar --zstd -xf ${runtime} usr/lib/systemd usr/share
            rm -rf usr/share/libalpm
            cp -a usr/. "$out/"
            popd
            rewritePaths() {
              ${rewritePaths}
            }
            rewritePaths "$out/share/droidloom/cell-template.json" \
              "$out/share/polkit-1/actions/org.droidloom.setup.policy" \
              "$out/lib/systemd/system/"*.service "$out/lib/systemd/user/"*.service
            jq --arg output "$out" '. + {nixStorePath: $output}' \
              "$out/share/droidloom/package.json" > "$TMPDIR/droidloom-package.json"
            mv "$TMPDIR/droidloom-package.json" "$out/share/droidloom/package.json"
            for program in "$out/bin/"*; do
              wrapProgram "$program" --prefix PATH : ${lib.makeBinPath hostTools}
            done
            wrapProgram "$out/lib/droidloom/droidloom-package-helper" \
              --prefix PATH : ${lib.makeBinPath hostTools}
          '';

          doInstallCheck = true;
          installCheckPhase = ''
            runHook preInstallCheck
            "$out/bin/droidloomctl" --help
            "$out/bin/droidloom-gapps" --help
            test -s "$out/lib/droidloom/images/images/system.img"
            test -s "$out/lib/droidloom/images/images/vendor.raw.img"
            test -x "$out/lib/droidloom/runtime/bin/droidloom-android-init"
            test -x "$out/lib/droidloom/droidloom-package-helper"
            runHook postInstallCheck
          '';

          meta = {
            description = "Run Android apps in native Wayland windows";
            homepage = "https://github.com/denialwm/droidloom";
            license = [
              lib.licenses.gpl3Plus
              lib.licenses.asl20
              lib.licenses.mit
            ];
            sourceProvenance = with lib.sourceTypes; [
              fromSource
              binaryNativeCode
            ];
            mainProgram = "droidloomctl";
            platforms = builtins.attrNames assets;
            maintainers = [ ];
          };
        };
      }
    );
}
