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
      extraCheck =
        config: _:
        builtins.elem config.programs.denial.package config.services.displayManager.sessionPackages
        && builtins.elem config.programs.denial.package config.environment.systemPackages;
    };
    flclash = {
      system = "x86_64-linux";
      option = [
        "programs"
        "flclash"
      ];
      config.users.users.tester.isNormalUser = true;
      extraCheck =
        config: evaluate:
        let
          tun = evaluate {
            enable = true;
            tunMode = true;
          };
        in
        !(config.systemd.services ? flclash-helper)
        && tun.programs.flclash.owner == "tester"
        && tun.systemd.services.flclash-helper.serviceConfig.Group == "users"
        && builtins.elem "FlClash" tun.networking.firewall.trustedInterfaces;
    };
    sing-box-app = {
      system = "x86_64-linux";
      option = [
        "programs"
        "sing-box-app"
      ];
      extraCheck =
        config: _:
        builtins.elem "multi-user.target" config.systemd.services.sing-box-daemon.wantedBy
        && builtins.any (
          package: package.outPath == config.programs.sing-box-app.package.outPath
        ) config.systemd.packages;
    };
    steam-aarch64 = {
      system = "aarch64-linux";
      option = [
        "programs"
        "steam-aarch64"
      ];
    };
  };
  moduleNames = builtins.attrNames (import ../modules/module-list.nix { inherit inputs; });
  check =
    name: case:
    let
      evaluate =
        settings:
        (inputs.nixpkgs.lib.nixosSystem {
          modules = [
            self.nixosModules.${name}
            {
              nixpkgs.hostPlatform = case.system;
              nixpkgs.overlays = [ self.overlays.default ];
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
      package = lib.getAttrFromPath (case.option ++ [ "package" ]) enabled;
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
    ) "${name}: an explicit package override must replace the default"
    && lib.assertMsg ((case.extraCheck or (_: _: true)) enabled
      evaluate
    ) "${name}: optional integration settings must remain compatible";
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.nixos-modules =
        assert lib.assertMsg (
          builtins.attrNames cases == moduleNames
        ) "Every NixOS module in modules/module-list.nix must have a module check";
        assert lib.assertMsg (
          builtins.attrNames (builtins.removeAttrs self.nixosModules [ "imports" ]) == moduleNames
        ) "Every module in modules/module-list.nix must be exported as nixosModules.<name>";
        assert lib.all (name: check name cases.${name}) (builtins.attrNames cases);
        pkgs.runCommand "nixos-module-checks" { } "touch $out";
    };
}
