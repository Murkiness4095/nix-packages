{ self, ... }:
{
  flake.nixosModules.droidloom =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.virtualisation.droidloom;
      kernel = config.lib.kernelConfig;
    in
    {
      options.virtualisation.droidloom = {
        enable = lib.mkEnableOption "Droidloom Android application runtime";
        gapps = lib.mkEnableOption "the optional Google apps add-on for Droidloom";
        package = lib.mkOption {
          type = lib.types.package;
          default = self.packages.${pkgs.stdenv.hostPlatform.system}.droidloom;
          description = "Droidloom package with matching Android partitions.";
        };
        user = lib.mkOption {
          type = lib.types.str;
          description = "Desktop account that can start and stop the Droidloom system service.";
        };
        gappsDirectory = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/var/lib/droidloom/gapps";
          description = ''
            Optional override for the repository-provided GApps add-on.
            The add-on must match this package's Android images.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = cfg.user != "root" && (config.users.users.${cfg.user}.isNormalUser or false);
            message = "Droidloom needs a normal desktop user in virtualisation.droidloom.user.";
          }
        ];

        system.requiredKernelConfig = [
          (kernel.isEnabled "ANDROID_BINDER_IPC")
          (kernel.isEnabled "ANDROID_BINDERFS")
          (kernel.isEnabled "MEMFD_CREATE")
        ];

        environment.systemPackages = [
          cfg.package
          (pkgs.makeDesktopItem {
            name = "droidloom";
            desktopName = "Droidloom";
            comment = "Start the Android application runtime";
            exec = "${lib.getExe cfg.package} start";
            icon = "applications-system";
            terminal = true;
            categories = [ "System" ];
          })
        ];
        environment.etc."droidloom/nix-gapps.json" = lib.mkIf cfg.gapps {
          text = builtins.toJSON (
            if cfg.gappsDirectory != null then
              toString cfg.gappsDirectory
            else
              toString (self.lib.mkDefaultDroidloomGapps pkgs.stdenv.hostPlatform.system cfg.package)
          );
        };
        systemd.packages = [ cfg.package ];
        systemd.services.droidloomd.serviceConfig.IPAccounting = false;

        security.polkit.enable = true;
        security.polkit.enablePkexecWrapper = true;
        security.polkit.extraConfig = ''
          polkit.addRule(function(action, subject) {
            if (action.id === "org.freedesktop.systemd1.manage-units" &&
                subject.user === ${builtins.toJSON cfg.user} &&
                action.lookup("unit") === "droidloomd.service" &&
                ["start", "stop"].indexOf(action.lookup("verb")) >= 0) {
              return polkit.Result.YES;
            }
          });
        '';
      };
    };
}
