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
        doona.secret = "0123456789abcdef";
        doona.openFirewall = true;
        initialConfigFiles."dns.dae".text = "dns { }";
      };
      extraCheck =
        config: evaluate:
        let
          readOnly = evaluate {
            enable = true;
            doona.enable = true;
          };
        in
        builtins.elem 9527 config.networking.firewall.allowedTCPPorts
        && lib.hasInfix "secret: '0123456789abcdef'" config.environment.etc."dae/api.dae".text
        && lib.hasInfix "config_write: true" config.environment.etc."dae/api.dae".text
        && !(lib.hasInfix "config_write" readOnly.environment.etc."dae/api.dae".text)
        && lib.any (rule: lib.hasPrefix "C /etc/dae/config.d/dns.dae" rule) config.systemd.tmpfiles.rules
        && lib.any (
          rule: lib.hasPrefix "C /etc/dae/config.d/routing.dae" rule
        ) config.systemd.tmpfiles.rules
        && lib.hasInfix "-c /etc/dae/config.dae" (
          lib.concatStrings config.systemd.services.dae.serviceConfig.ExecStart
        );
    };
    droidloom = {
      system = "x86_64-linux";
      option = [
        "programs"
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
        && config.systemd.services.droidloomd.restartIfChanged == false
        && builtins.elem config.programs.droidloom.package config.services.udev.packages
        && gapps.programs.droidloom.package.pname == "droidloom-gapps"
        && lib.any (mount: mount.where == "/usr/lib/droidloom") gapps.systemd.mounts
        && lib.any (rule: lib.hasPrefix "L+ /usr/share/droidloom" rule) gapps.systemd.tmpfiles.rules;
    };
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
    honk-core = {
      system = "x86_64-linux";
      option = [
        "services"
        "honk-core"
      ];
      extraCheck =
        config: _:
        let
          generated = config.environment.etc."honk/config.d/10-nix.dae".text;
        in
        builtins.elem "nfnetlink_queue" config.boot.kernelModules
        && lib.hasInfix "native_api" generated
        && lib.hasInfix "ui:" generated;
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
