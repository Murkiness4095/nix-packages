{
  lib,
  ...
}:
{
  perSystem =
    {
      pkgs,
      system,
      ...
    }:
    let
      version = "0-unstable-2026-12-08";
      rev = "41803a674cea97f539ebe04cef28260efd7a2e48";
      isLinux = pkgs.stdenv.hostPlatform.isLinux;
      src = pkgs.fetchFromGitHub {
        owner = "Viking602";
        repo = "Kephal";
        inherit rev;
        hash = "sha256-ZU5KbGntrii179qldnF4tKG8bWz+5L2kfqtBloLzpus=";
      };

      # Kephal pins MyGo v1.0.0-beta.2, whose window.laidOut panics with
      # "slice bounds out of range [:-1]" when the first layout arrives
      # before any size history exists. v1.0.0-beta.6 guards that slice.
      mygoSrc = pkgs.fetchurl {
        url = "https://github.com/egoist/mygo/archive/refs/tags/v1.0.0-beta.6.tar.gz";
        hash = "sha256-P0xRwDedUUCrWuCHBGz/ybgKQCPafHUXG/9CJY2XMCw=";
      };

      # MyGo loads its Linux backend with purego instead of cgo. This is the
      # complete set of dlopen targets used by Kephal's MyGo version, including
      # the GTK rendering data dependencies and both tray implementations.
      runtimeLibraries = with pkgs; [
        gtk4
        gdk-pixbuf
        at-spi2-core
        glib
        cairo
        pango
        harfbuzz
        fontconfig
        vulkan-loader
        webkitgtk_6_0
        libsoup_3
        libX11
        libXtst
        wayland
        gtk4-layer-shell
        libsecret
        libdbusmenu-gtk3
        libayatana-appindicator
        libappindicator-gtk3
        libglvnd
        libpulseaudio
        alsa-lib
      ];
      runtimeTools = with pkgs; [
        bash
        curl
        xdg-utils
      ];

      desktopItem = pkgs.makeDesktopItem {
        name = "kephal";
        desktopName = "Kephal";
        comment = "Native, local-first multi-agent engineering workbench";
        exec = "kephal";
        icon = "kephal";
        categories = [ "Development" ];
        startupWMClass = "kephal";
      };

      kephal = pkgs.buildGoModule {
        pname = "kephal";
        inherit version src;
        vendorHash = "sha256-gKZmlvFF4CfqYF5ffX7Xrob8vrmX8eqYKQXqIP+S0m0=";

        subPackages = [ "cmd/kephal" ];
        # Upstream never creates a StatusNotifierItem, so panels such as
        # Noctalia cannot show an entry for a running Kephal window.
        patches = [ ./tray.patch ];
        env.CGO_ENABLED = 0;
        doCheck = false;

        postPatch = ''
          # Build against v1.0.0-beta.6 (see mygoSrc) through a local replace,
          # so go.sum keeps the pinned module's entries untouched.
          mkdir -p _vendor
          tar -xzf ${mygoSrc} -C _vendor
          mv _vendor/mygo-1.0.0-beta.6 _vendor/mygo
          chmod -R u+w _vendor/mygo
          printf '\nreplace github.com/egoist/mygo => ./_vendor/mygo\n' >> go.mod

          # The CUA driver installer hardcodes /bin/bash, which does not exist
          # on NixOS. Resolve bash from the wrapped PATH instead.
          substituteInPlace internal/cua/installer.go \
            --replace-fail '/bin/bash' 'bash'
        '';

        nativeBuildInputs = [ pkgs.makeWrapper ] ++ lib.optional isLinux pkgs.wrapGAppsHook3;
        buildInputs = lib.optionals isLinux runtimeLibraries;
        dontWrapGApps = true;

        postInstall = lib.optionalString isLinux ''
          # MyGo derives the Wayland app_id from os.Executable(). Keeping the
          # real binary named "kephal" lets Noctalia match running windows to
          # kephal.desktop instead of the wrapper's ".kephal-wrapped" name.
          mkdir -p "$out/libexec"
          mv "$out/bin/kephal" "$out/libexec/kephal"

          install -Dm644 ${src}/assets/brand/mark-color-onlight.svg \
            "$out/share/icons/hicolor/scalable/apps/kephal.svg"
          install -Dm644 ${src}/internal/ui/brand/kephal-win-256.png \
            "$out/share/icons/hicolor/256x256/apps/kephal.png"
          install -Dm644 ${src}/internal/ui/brand/kephal-win-256.png \
            "$out/share/pixmaps/kephal.png"
          install -Dm644 ${desktopItem}/share/applications/kephal.desktop \
            "$out/share/applications/kephal.desktop"
        '';
        postFixup = lib.optionalString isLinux ''
          makeWrapper "$out/libexec/kephal" "$out/bin/kephal" \
            "''${gappsWrapperArgs[@]}" \
            --prefix PATH : ${lib.makeBinPath runtimeTools} \
            --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibraries}
        '';

        passthru.runtimeLibraries = runtimeLibraries;

        meta = {
          description = "Native, local-first multi-agent engineering workbench built with Go and MyGo";
          homepage = "https://github.com/Viking602/Kephal";
          license = lib.licenses.mit;
          mainProgram = "kephal";
          platforms = [
            "x86_64-linux"
            "aarch64-linux"
            "aarch64-darwin"
          ];
        };
      };
    in
    lib.mkIf
      (builtins.elem system [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ])
      {
        packages.kephal = kephal;

        checks = lib.optionalAttrs isLinux {
          kephal-runtime = pkgs.runCommand "kephal-runtime-check" { } ''
            export HOME="$(mktemp -d)"
            export XDG_CONFIG_HOME="$HOME/.config"
            export XDG_DATA_HOME="$HOME/.local/share"
            export XDG_CACHE_HOME="$HOME/.cache"
            mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME"

            test -x ${lib.getExe kephal}
            test -x ${kephal}/libexec/kephal
            test -s ${kephal}/share/applications/kephal.desktop
            test -s ${kephal}/share/icons/hicolor/scalable/apps/kephal.svg
            test -s ${kephal}/share/icons/hicolor/256x256/apps/kephal.png
            test -s ${kephal}/share/pixmaps/kephal.png
            grep -qx 'Exec=kephal' ${kephal}/share/applications/kephal.desktop
            grep -qx 'Icon=kephal' ${kephal}/share/applications/kephal.desktop
            grep -qx 'StartupWMClass=kephal' ${kephal}/share/applications/kephal.desktop

            set +e
            output=$(${lib.getExe kephal} --help 2>&1)
            status=$?
            set -e
            if [ "$status" -ne 0 ]; then
              printf 'kephal --help failed (%s):\n%s\n' "$status" "$output" >&2
              exit 1
            fi
            case "$output" in
              *"mygo: "*)
                printf 'MyGo runtime library error:\n%s\n' "$output" >&2
                exit 1
                ;;
              *"Usage of gui:"*) ;;
              *)
                printf 'unexpected kephal --help output:\n%s\n' "$output" >&2
                exit 1
                ;;
            esac
            touch "$out"
          '';
        };
      };
}
