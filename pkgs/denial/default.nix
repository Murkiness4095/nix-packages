{
  lib,
  pkgs,
  inputs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
let
  denialInput = inputs.denial;
  rev = denialInput.rev or "unknown";
  shortRev = denialInput.shortRev or (builtins.substring 0 12 rev);
  # lib.fileset (used by upstream's package expression) needs a path value,
  # while flake inputs expose their store path as a string.
  src = /. + builtins.unsafeDiscardStringContext denialInput.outPath;

  # Reuse upstream's locked Nixpkgs for the Flutter engine producer. The raw
  # engine derivation then matches the one upstream publishes to its cache,
  # while the compositor and shell below still use this repository's package
  # set.
  flutterNixpkgs = denialInput.inputs.nixpkgs.outPath;

  version = "0.0.0+git.${shortRev}";
  buildIdentity = "nix.git.${shortRev}";

  cleanSrc = pkgs.lib.cleanSourceWith {
    name = "source";
    inherit src;
    filter =
      path: type:
      let
        name = baseNameOf (toString path);
      in
      !(
        type == "directory"
        && builtins.elem name [
          ".dart_tool"
          ".git"
          "build"
          "out"
          "profiling"
          "target"
        ]
      )
      && name != "libflutter_engine.so";
  };

  upstreamOverlay = import (src + "/nix/overlay.nix") {
    inherit
      src
      flutterNixpkgs
      version
      buildIdentity
      ;
    pluginCollection = denialInput.inputs.denialPlugins;
    denialApps = denialInput.inputs.denialApps;
    gpui = denialInput.inputs.gpui;
    sourceRevision = rev;
  };

  denialPackages = pkgs.extend upstreamOverlay;

  # Flutter's GN configuration links with --unwindlib=libunwind, but the
  # nixpkgs clang substituted for Flutter's bundled clang has no libunwind in
  # its link path and defaults to --rtlib=libgcc. Keep the default clang and
  # force the matching libgcc unwinder instead.
  enginePackages = denialPackages.extend (
    final: previous: {
      clang = previous.symlinkJoin {
        name = "clang-libgcc-unwinder";
        paths = [ previous.clang ];
        postBuild = ''
          for compiler in clang clang++; do
            rm -f "$out/bin/$compiler"
            printf '%s\n' \
              '#!${previous.runtimeShell}' \
              'export NIX_CFLAGS_LINK_x86_64_unknown_linux_gnu="''${NIX_CFLAGS_LINK_x86_64_unknown_linux_gnu:-} --unwindlib=libgcc"' \
              'exec ${previous.clang}/bin/'"$compiler"' "$@"' \
              > "$out/bin/$compiler"
            chmod +x "$out/bin/$compiler"
          done
        '';
      };
    }
  );

  # Pinned engine artifacts are not available for this compiler, so build the
  # engine from source with the compiler-rt default above.
  sourceEngine = enginePackages.callPackage (src + "/nix/flutter-engine-source.nix") {
    inherit flutterNixpkgs;
  };
  denialFlutter = enginePackages.callPackage (src + "/nix/flutter-engine.nix") {
    inherit flutterNixpkgs;
    releaseEngineOverride = sourceEngine;
  };

  denialPackagesWithEngine = denialPackages.extend (_: _: { inherit denialFlutter; });

  denial = denialPackagesWithEngine.callPackage (src + "/nix/package.nix") {
    src = cleanSrc;
    inherit version buildIdentity;
    sourceRevision = rev;
    taskbarSrc = denialInput.inputs.denialPlugins + "/plugins/denial_taskbar";
    denialAppsSrc = denialInput.inputs.denialApps;
    gpuiSrc = denialInput.inputs.gpui;
  };
in
lib.optionalAttrs (system == "x86_64-linux") {
  packages.denial = denial.overrideAttrs (previous: {
    meta = (previous.meta or { }) // {
      sourceProvenance = [ lib.sourceTypes.fromSource ];
    };
  });
}
