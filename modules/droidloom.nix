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
    gapps = lib.mkEnableOption "Google apps, chosen before Android first starts";
    package = lib.mkOption {
      type = lib.types.package;
      default = if cfg.gapps then pkgs.droidloom-gapps else pkgs.droidloom;
      defaultText = lib.literalMD "`pkgs.droidloom`, or `pkgs.droidloom-gapps` when `gapps` is enabled";
      description = "Droidloom package to use.";
    };
    user = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Desktop account allowed to start and stop the Droidloom system service.
        When null, no polkit rule is installed.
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

    systemd.packages = [ cfg.package ];
    services.udev.packages = [ cfg.package ];

    # The released binaries expect the upstream Arch layout under /usr.
    systemd.mounts = [
      {
        what = "${cfg.package}/lib/droidloom";
        where = "/usr/lib/droidloom";
        type = "none";
        options = "bind,ro";
        wantedBy = [ "local-fs.target" ];
        # A running Android keeps the files it started with.
        mountConfig.LazyUnmount = true;
      }
    ];
    systemd.tmpfiles.rules = [
      "L+ /usr/share/droidloom - - - - ${cfg.package}/share/droidloom"
      "d /usr/lib/systemd/user 0755 root root -"
      "L+ /usr/lib/systemd/user/droidloom.service - - - - ${cfg.package}/lib/systemd/user/droidloom.service"
    ]
    ++ map (name: "L+ /usr/bin/${name} - - - - ${cfg.package}/bin/${name}") [
      "droidloom-applications"
      "droidloom-supervisor"
      "droidloom-wayland"
      "droidloomctl"
    ];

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
