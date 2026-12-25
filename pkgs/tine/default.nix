{
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
in
lib.optionalAttrs
  (builtins.elem system [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ])
  {
    packages.tine =
      let
        version = "0.9.3";
        # CI observes different fetchFromGitHub hashes on Linux and macOS.
        srcHash =
          if isDarwin then
            "sha256-mk08YHa9tEntSZeo/o1qaVPRqulZUHJwpRJtIJP4s6U="
          else
            "sha256-d9MapqjCmiDL2gKcSUo+LLCyPGHvkuZyR61df7qXfSY=";
        npmDepsHash = "sha256-LhRtpv8ZDXbsbUhDh6PqgUDy3VFaBa9OdcWLx0yL580=";
      in
      pkgs.rustPlatform.buildRustPackage (finalAttrs: {
        pname = "tine";
        inherit version;

        src = pkgs.fetchFromGitHub {
          owner = "martinkoutecky";
          repo = "tine";
          rev = "v${version}";
          hash = srcHash;
        };

        cargoLock = {
          lockFile = ./Cargo.lock;
          outputHashes = {
            "lsdoc-0.5.11" = "sha256-/inGbs4Jd25wE9to2bz04t8hc4JHUDmQmdO5q4DL5wQ=";
          };
        };

        # Close to tray: https://github.com/martinkoutecky/tine/issues/1103
        patches = [
          ./close-to-tray.patch
          ./graph-load-stack.patch
          ./linux-launch-checkpoint.patch
        ];

        npmDeps = pkgs.fetchNpmDeps {
          inherit (finalAttrs) src;
          hash = npmDepsHash;
        };

        nativeBuildInputs = [
          pkgs.cargo-tauri.hook
          pkgs.nodejs
          pkgs.npmHooks.npmConfigHook
          pkgs.pkg-config
          pkgs.emscripten
        ]
        ++ lib.optionals isLinux [
          pkgs.autoPatchelfHook
          pkgs.wrapGAppsHook3
        ]
        ++ lib.optionals isDarwin [ pkgs.darwin.autoSignDarwinBinariesHook ];

        buildInputs =
          lib.optionals isLinux [
            pkgs.dbus
            pkgs.glib-networking
            pkgs.gtk3
            pkgs.libayatana-appindicator
            pkgs.libgit2
            pkgs.librsvg
            pkgs.libsoup_3
            pkgs.openssl
            pkgs.webkitgtk_4_1
            pkgs.zlib
            pkgs.zstd
          ]
          ++ lib.optionals isDarwin [
            pkgs.apple-sdk
            pkgs.openssl
            pkgs.zstd
          ];

        # libappindicator-sys dlopens the tray library, so it never shows up
        # as a NEEDED entry; keep it in the closure and on the RPATH.
        runtimeDependencies = lib.optionals isLinux [ pkgs.libayatana-appindicator ];

        # The frontend build compiles the OpenJPEG wasm decoder with the
        # packager's Emscripten (upstream supports any >= 3.1.69).
        env.TINE_PDFJS_EMCC = "${pkgs.emscripten}/bin/emcc";

        # Nix owns updates: do not create or sign updater artifacts.
        tauriBuildFlags = [
          "--config"
          "{\"bundle\":{\"createUpdaterArtifacts\":false}}"
        ];

        # The upstream suite needs a browser, a live session and network.
        doCheck = false;

        postInstall = lib.optionalString isDarwin ''
          mkdir -p $out/bin
          ln -s $out/Applications/Tine.app/Contents/MacOS/tine $out/bin/tine
        '';

        meta = {
          description = "Fast, local-first Logseq-compatible outliner";
          homepage = "https://tine.page";
          license = lib.licenses.agpl3Only;
          mainProgram = "tine";
          sourceProvenance = [ lib.sourceTypes.fromSource ];
        };
      });
  }
