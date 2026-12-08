{
  inputs,
  lib,
  self,
  ...
}:
let
  cases = {
    dae = {
      system = "x86_64-linux";
      option = [
        "services"
        "dae"
      ];
      options = {
        config = "global { tproxy_port: 12345 }";
        doona.openFirewall = true;
      };
      extraCheck =
        config: _:
        builtins.elem 9527 config.networking.firewall.allowedTCPPorts
        && lib.any (entry: lib.hasPrefix "api.dae:" entry) (
          config.systemd.services.dae.serviceConfig.LoadCredential
        );
    };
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
      extraCheck =
        config: evaluate:
        let
          gapps = evaluate {
            enable = true;
            user = "tester";
            gapps = true;
          };
        in
        config.systemd.services.droidloomd.serviceConfig.IPAccounting == false
        && gapps.environment.etc."droidloom/nix-gapps.json".text != "";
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
    honk-core = {
      system = "x86_64-linux";
      option = [
        "services"
        "honk-core"
      ];
      extraCheck =
        config: _:
        builtins.elem "nfnetlink_queue" config.boot.kernelModules
        && lib.hasInfix "native_api" (
          builtins.readFile config.environment.etc."honk/config.d/10-nix.dae".source
        )
        && lib.hasInfix "ui:" (builtins.readFile config.environment.etc."honk/config.d/10-nix.dae".source);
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
        let
          denialArm = cases.denial // {
            system = "aarch64-linux";
            config.i18n.inputMethod = {
              enable = true;
              type = "fcitx5";
            };
            extraCheck =
              config: _: builtins.elem "denial-session.target" config.systemd.user.services.fcitx5.wantedBy;
          };
        in
        assert lib.assertMsg (
          builtins.attrNames cases == moduleNames
        ) "Every NixOS module in modules/module-list.nix must have a module check";
        assert lib.assertMsg (
          builtins.attrNames (builtins.removeAttrs self.nixosModules [ "imports" ]) == moduleNames
        ) "Every module in modules/module-list.nix must be exported as nixosModules.<name>";
        assert lib.all (name: check name cases.${name}) (builtins.attrNames cases);
        assert check "denial" denialArm;
        pkgs.runCommand "nixos-module-checks" { } "touch $out";
    };
}
