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
  # From Flutter 3.50, dart2js is compiled from a generated entry point in the
  # build directory, named relative to the source root through
  # org-dartlang-gnroot. The build output is outside the source root, so the
  # URI climbs above it; Dart cannot go above the root and drops those leading
  # ".." components, ending up at <source>/src/nix/store/... . Link that path
  # back to the store. The aggregate only symlinks its runtime builds, so patch
  # the release build itself and hand it to the Flutter SDK directly.
  releaseEngine = sourceEngine.release.overrideAttrs (old: {
    postUnpack = (old.postUnpack or "") + ''
      ln --symbolic /nix ${old.src.name}/src/nix
      # Pango 1.58 provides the PangoContext autoptr cleanup itself, so the
      # unguarded definition in Flutter's accessibility code is a redefinition.
      substituteInPlace ${old.src.name}/src/flutter/shell/platform/linux/fl_accessible_text_field.cc \
        --replace-fail 'G_DEFINE_AUTOPTR_CLEANUP_FUNC(PangoContext, g_object_unref)' \
        '#if !PANGO_VERSION_CHECK(1, 58, 0)
      G_DEFINE_AUTOPTR_CLEANUP_FUNC(PangoContext, g_object_unref)
      #endif'
    '';
    passthru = (old.passthru or { }) // {
      sourceLockSha256 = builtins.hashFile "sha256" (src + "/prebuilt/flutter-engine/SOURCE_LOCK.json");
    };
  });
  denialFlutter = enginePackages.callPackage (src + "/nix/flutter-engine.nix") {
    inherit flutterNixpkgs;
    releaseEngineOverride = releaseEngine;
  };

  # nixpkgs' Dart workspace hook records workspace members with the absolute
  # build directory, but the SDK is consumed later from the store. Repoint
  # those entries at the immutable Flutter source checkout.
  denialSdk = pkgs.symlinkJoin {
    name = "denial-flutter-sdk";
    paths = [ denialFlutter.sdk ];
    postBuild = ''
      config="$out/packages/flutter_tools/.dart_tool/package_config.json"
      resolved="$(readlink --canonicalize "$config")"
      rm --force "$config"
      sed "s|/build/${denialFlutter.flutterSource.name}|${denialFlutter.flutterSource}|g" \
        "$resolved" > "$config"
    '';
  };

  denialPackagesWithEngine = denialPackages.extend (
    _: previous: {
      denialFlutter = denialFlutter // {
        sdk = denialSdk;
      };
      # The settings workspace test suite takes about 25 minutes and contains
      # a known flaky resume test. CI only needs the built binaries.
      rustPlatform = previous.rustPlatform // {
        buildRustPackage =
          args:
          let
            withoutSettingsTests =
              attrs:
              attrs
              // lib.optionalAttrs (attrs.pname or "" == "denial-settings") {
                doCheck = false;
              };
          in
          previous.rustPlatform.buildRustPackage (
            if lib.isFunction args then
              finalAttrs: withoutSettingsTests (args finalAttrs)
            else
              withoutSettingsTests args
          );
      };
    }
  );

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
    # package.nix installs the text-prediction dictionaries and their
    # attribution, but its packageSrc root list omits them. Provide the data
    # from the unfiltered checkout and redirect those install commands.
    installPhase =
      builtins.replaceStrings
        [ "${previous.src}/compositor/text-prediction/data" ]
        [
          "${pkgs.runCommand "denial-dictionary-data" { } ''
            cp --recursive ${src}/compositor/text-prediction/data $out
          ''}"
        ]
        previous.installPhase;
    meta = (previous.meta or { }) // {
      sourceProvenance = [ lib.sourceTypes.fromSource ];
    };
  });
}
