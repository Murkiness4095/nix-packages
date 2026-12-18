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

  upstreamOverlay = import (src + "/nix/overlay.nix") {
    inherit src flutterNixpkgs;
    pluginCollection = denialInput.inputs.denialPlugins;
    denialApps = denialInput.inputs.denialApps;
    gpui = denialInput.inputs.gpui;
    version = "0.0.0+git.${shortRev}";
    buildIdentity = "nix.git.${shortRev}";
    sourceRevision = rev;
  };

  denialPackages = pkgs.extend upstreamOverlay;
in
lib.optionalAttrs (system == "x86_64-linux") {
  packages.denial = denialPackages.denial.overrideAttrs (previous: {
    meta = (previous.meta or { }) // {
      sourceProvenance = [ lib.sourceTypes.fromSource ];
    };
  });
}
