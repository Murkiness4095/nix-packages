{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.droidloom;
  kernel = config.lib.kernelConfig;
  dmaHeap = config.boot.kernelPackages.callPackage ../pkgs/droidloom/dma-heap.nix { };
in
{
  options.programs.droidloom = {
    enable = lib.mkEnableOption "Droidloom, Android applications in native Wayland windows";
    gapps = lib.mkEnableOption "the optional Google apps add-on for Droidloom";
    package = lib.mkPackageOption pkgs "droidloom" {
      extraDescription = "Matching Android partitions are built into the package.";
    };
    user = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Desktop account allowed to start and stop the Droidloom system service.
        When null, no polkit rule is installed.
      '';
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
        assertion =
          cfg.user == null || (cfg.user != "root" && (config.users.users.${cfg.user}.isNormalUser or false));
        message = "Droidloom needs a normal desktop user in programs.droidloom.user.";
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

    environment.etc = lib.mkIf cfg.gapps {
      "droidloom/nix-gapps.json".text = builtins.toJSON (
        if cfg.gappsDirectory != null then
          toString cfg.gappsDirectory
        else
          toString (cfg.package.mkDefaultDroidloomGapps pkgs.stdenv.hostPlatform.system cfg.package)
      );
    };

    systemd.packages = [ cfg.package ];
    services.udev.packages = [ cfg.package ];

    # An update applies at Droidloom's next start; restarting would kill the
    # running Android instance.
    systemd.services.droidloomd = {
      restartIfChanged = false;
      serviceConfig.IPAccounting = false;
    };
    # The greeter's session must not start the user service too; the desktop
    # user's first start enables it.
    systemd.user.services.droidloom = {
      enableDefaultPath = false;
      restartIfChanged = false;
    };

    systemd.services.droidloom-dma-heap =
      lib.mkIf (lib.elem "nvidia" config.services.xserver.videoDrivers)
        {
          description = "Buffers NVIDIA GPUs share with Android";
          wantedBy = [ "droidloomd.service" ];
          before = [ "droidloomd.service" ];
          unitConfig.ConditionPathExists = "!/dev/dma_heap/system";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.kmod}/bin/insmod ${dmaHeap}/droidloom_dma_heap.ko";
          };
        };

    security.polkit.enable = true;
    security.polkit.enablePkexecWrapper = true;
    security.polkit.extraConfig = lib.mkIf (cfg.user != null) ''
      polkit.addRule(function(action, subject) {
        if (action.id === "org.freedesktop.systemd1.manage-units" &&
            subject.user === ${builtins.toJSON cfg.user} &&
            action.lookup("unit") === "droidloomd.service" &&
            ["start", "stop"].indexOf(action.lookup("verb")) >= 0) {
          return polkit.Result.YES;
        }
      });
    '';

    services.pipewire.enable = lib.mkDefault true;
  };
}
