{ inputs, self, ... }:
{
  flake.nixosModules.denial =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      useFcitx =
        pkgs.stdenv.hostPlatform.isAarch64
        && config.programs.denial.enable
        && config.i18n.inputMethod.enable
        && config.i18n.inputMethod.type == "fcitx5";
    in
    {
      imports = [ (inputs.denial-source + "/nix/module.nix") ];
      programs.denial.package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.denial;
      environment.etc."denial/session.conf".text = lib.mkIf useFcitx (
        lib.mkAfter ''
          export GTK_IM_MODULE=fcitx
          export QT_IM_MODULE=fcitx
          export XMODIFIERS=@im=fcitx
        ''
      );

      systemd.user.services.fcitx5 = lib.mkIf useFcitx {
        description = "Fcitx5 input method for Denial";
        wantedBy = [ "denial-session.target" ];
        partOf = [ "denial-session.target" ];
        serviceConfig = {
          ExecStart = "${config.i18n.inputMethod.package}/bin/fcitx5";
          Restart = "on-failure";
        };
      };

      assertions = lib.optionals config.programs.denial.enable [
        {
          assertion = !config.programs.denial.engine.buildFromSource;
          message = "The nix-packages Denial package uses the release Flutter engine.";
        }
        {
          assertion = !config.programs.denial.plugins.enable;
          message = "The nix-packages Denial module does not yet provide the plugin manager.";
        }
      ];
    };
}
