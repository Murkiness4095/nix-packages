{ lib, self, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.flclash-helper = pkgs.testers.runNixOSTest {
        name = "flclash-helper";

        nodes.machine = {
          imports = [ self.nixosModules.flclash ];
          programs.flclash.package = self.packages.${system}.flclash;

          users.groups.flclash-tester = { };
          users.users.tester = {
            isNormalUser = true;
            group = "flclash-tester";
          };

          programs.flclash = {
            enable = true;
            tunMode = true;
            owner = "tester";
          };
        };

        testScript = ''
          socket = "/run/flclash/helper.sock"
          machine.wait_for_unit("flclash-helper.service")
          machine.wait_until_succeeds(f"test -S {socket}")
          machine.succeed(f"test $(stat -c %U:%G:%a {socket}) = root:flclash-tester:660")

          machine.succeed("systemctl stop flclash-helper.service")
          machine.wait_until_succeeds(f"test ! -e {socket}")
          machine.succeed("systemctl start flclash-helper.service")
          machine.wait_until_succeeds(f"test -S {socket}")
        '';
      };
    };
}
