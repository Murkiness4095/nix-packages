{
  lib,
  ...
}:
let
  version = "0-unstable-2026-12-06";
  rev = "b02d13ca5686db105f23e672f3c1100b3fa3de6a";
in
{
  perSystem =
    {
      pkgs,
      system,
      ...
    }:
    lib.mkIf
      (builtins.elem system [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ])
      {
        packages.kephal = pkgs.buildGoModule {
          pname = "kephal";
          inherit version;
          src = pkgs.fetchFromGitHub {
            owner = "Viking602";
            repo = "Kephal";
            inherit rev;
            hash = "sha256-LFxxe04Yh2b/XdZ3auN4W2VDHTSaxC1eBGzOw5MGTpw=";
          };
          vendorHash = "sha256-MeYwR+b5D8SWX163S5LfgTRMocBMPAAhkVWJ52pzsR8=";

          subPackages = [ "cmd/kephal" ];
          env.CGO_ENABLED = 0;
          doCheck = false;

          # MyGo's Linux backend dlopens GTK 3, Pango, WebKitGTK 4.1, epoxy,
          # GL and audio libraries at run time with purego instead of linking
          # cgo, so every library in its dlopen list must be on the search
          # path. Pango/fontconfig/harfbuzz draw the text; without them MyGo
          # renders layout boxes with no glyphs.
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postFixup = lib.optionalString (pkgs.stdenv.hostPlatform.isLinux) ''
            wrapProgram "$out/bin/kephal" \
              --prefix LD_LIBRARY_PATH : ${
                lib.makeLibraryPath (
                  with pkgs;
                  [
                    gtk3
                    glib
                    cairo
                    pango
                    harfbuzz
                    fontconfig
                    libepoxy
                    webkitgtk_4_1
                    libsoup_3
                    libX11
                    libXtst
                    wayland
                    gtk-layer-shell
                    libsecret
                    libdbusmenu-gtk3
                    libayatana-appindicator
                    libglvnd
                    libpulseaudio
                    alsa-lib
                  ]
                )
              }
          '';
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
      };
}
