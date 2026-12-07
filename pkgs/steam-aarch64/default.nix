{ inputs, lib, ... }:
{
  perSystem =
    { system, ... }:
    lib.mkIf (system == "aarch64-linux") {
      packages.steam-aarch64 =
        let
          # Steam is unfree and its GTK 3 dependency is marked broken upstream.
          pkgs = import inputs.nixpkgs {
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
        pkgs.callPackage (inputs.steam-aarch64-source + "/package.nix") { };
    };
}
