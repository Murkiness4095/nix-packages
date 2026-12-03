{
  inputs,
  lib,
  self,
  ...
}:
let
  cases = {
    denial = {
      system = "x86_64-linux";
      option = [
        "programs"
        "denial"
      ];
    };
    droidloom = {
      system = "x86_64-linux";
      option = [
        "virtualisation"
        "droidloom"
      ];
      config.users.users.tester.isNormalUser = true;
      options.user = "tester";
    };
    steam-aarch64 = {
      system = "aarch64-linux";
      option = [
        "programs"
        "steam-aarch64"
      ];
    };
  };
  moduleFiles = lib.filterAttrs (
    name: kind: kind == "regular" && name != "default.nix" && lib.hasSuffix ".nix" name
  ) (builtins.readDir ../modules);
  check =
    name: case:
    let
      package = self.packages.${case.system}.${name};
      evaluate =
        settings:
        (inputs.nixpkgs.lib.nixosSystem {
          modules = [
            self.nixosModules.${name}
            {
              nixpkgs.hostPlatform = case.system;
              system.stateVersion = "26.05";
            }
            (case.config or { })
            (lib.setAttrByPath case.option settings)
          ];
        }).config;
      installed =
        config: target: lib.any (pkg: pkg.outPath == target.outPath) config.environment.systemPackages;
      disabled = evaluate { };
      enabled = evaluate ({ enable = true; } // (case.options or { }));
      override = package.overrideAttrs { name = "${name}-module-check-override"; };
      enabledOverride = evaluate (
        {
          enable = true;
          package = override;
        }
        // (case.options or { })
      );
    in
    lib.assertMsg (
      !(lib.getAttrFromPath case.option disabled).enable && !installed disabled package
    ) "${name}: importing the module must not enable or install it"
    && lib.assertMsg (installed enabled package) "${name}: enabling the module must install its default flake package"
    && lib.assertMsg (
      installed enabledOverride override && !installed enabledOverride package
    ) "${name}: an explicit package override must replace the default";
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.nixos-modules =
        assert lib.assertMsg (
          builtins.attrNames cases == builtins.attrNames self.nixosModules
        ) "Every exported NixOS module must have a module check";
        assert lib.assertMsg (
          map (lib.removeSuffix ".nix") (builtins.attrNames moduleFiles) == builtins.attrNames cases
        ) "Every modules/<name>.nix must be exported and checked";
        assert lib.all (name: check name cases.${name}) (builtins.attrNames cases);
        pkgs.runCommand "nixos-module-checks" { } "touch $out";
    };
}
