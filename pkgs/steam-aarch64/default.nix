{
  inputs,
  lib,
  pkgs,
  system ? pkgs.stdenv.hostPlatform.system,
  ...
}:
lib.optionalAttrs (system == "aarch64-linux") {
  packages.steam-aarch64 =
    let
      # Steam is unfree and its GTK 3 dependency is marked broken upstream.
      steamPkgs = import inputs.nixpkgs {
        inherit system;
        config = {
          allowUnfreePredicate =
            pkg:
            builtins.elem (lib.getName pkg) [
              "steam"
              "steam-unwrapped"
              "steam-aarch64-unwrapped"
            ];
          problems.handlers."gtk+".broken = "warn";
        };
      };
    in
    (steamPkgs.callPackage (inputs.steam-aarch64-source + "/package.nix") { }).overrideAttrs (old: {
      meta = (old.meta or { }) // {
        sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
      };
      passthru = (old.passthru or { }) // {
        nixosModule = inputs.steam-aarch64-source + "/module.nix";
      };
    });
}
