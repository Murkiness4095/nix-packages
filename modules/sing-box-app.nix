# The desktop client talks to the root daemon over /run/sing-box.socket.
# Upstream ships the unit and polkit actions inside the package, but NixOS
# only installs units from packages listed in systemd.packages, and the
# service still has to be enabled explicitly.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.sing-box-app;
in
{
  options.programs.sing-box-app = {
    enable = lib.mkEnableOption "sing-box 桌面客户端及其系统服务";

    package = lib.mkPackageOption pkgs "sing-box-app" { };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    systemd.packages = [ cfg.package ];
    systemd.services.sing-box-daemon.wantedBy = [ "multi-user.target" ];

    # The client starts and stops the daemon through polkit.
    security.polkit.enable = true;
  };
}
