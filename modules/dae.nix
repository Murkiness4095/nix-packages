# dae's native API can serve doona as its web UI and edit the configuration,
# but only for the managed layout: an entry config that includes exactly
# config.d/*.dae and api.dae, one section per file, and a writable config.d.
# This module replaces the nixpkgs `services.dae` module and builds that tree.
# global.dae and api.dae stay Nix-managed; the other fragments are seeded once
# and then belong to dae and the panel.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    literalExpression
    types
    mkPackageOption
    ;

  cfg = config.services.dae;

  configDir = cfg.configDir;
  fragmentDir = "${configDir}/config.d";
  entryPath = "${configDir}/config.dae";
  apiPath = "${configDir}/api.dae";

  assets = cfg.assets;
  genAssetsDrv =
    paths:
    pkgs.symlinkJoin {
      name = "dae-assets";
      inherit paths;
    };

  isLoopback = address: address == "::1" || lib.hasPrefix "127." address;

  quote = value: "'" + builtins.replaceStrings [ "'" ] [ "\\'" ] value + "'";

  globalText = ''
    global {
        tproxy_port: ${toString cfg.tproxyPort}
        wan_interface: ${cfg.wanInterface}
        ${lib.optionalString (cfg.lanInterface != "") "lan_interface: ${cfg.lanInterface}"}
        log_level: ${cfg.logLevel}
    }
  '';

  apiText = ''
    api {
        enabled: true
        listen: ${quote "${cfg.doona.listenAddress}:${toString cfg.doona.port}"}
        ${lib.optionalString cfg.doona.enable "ui: ${quote "${cfg.doona.package}"}"}
        ${
          if cfg.doona.secret != null then
            "secret: ${quote cfg.doona.secret}\n    config_write: ${lib.boolToString cfg.doona.configWrite}"
          else if cfg.doona.secretFile != null then
            "secret: 'replace-at-startup'\n    config_write: ${lib.boolToString cfg.doona.configWrite}"
          else
            lib.optionalString cfg.doona.allowAnonymousLoopback "allow_anonymous_loopback: true"
        }
    }
  '';

  # The file-based secret is only read when the service starts. The api block
  # written by environment.etc is a placeholder that this script replaces.
  apiWriter = lib.optional (cfg.doona.secretFile != null) (
    pkgs.writeShellScript "write-dae-api" ''
      set -euo pipefail
      umask 077
      secret=$(tr -d '\r\n' < ${lib.escapeShellArg (toString cfg.doona.secretFile)})
      secret=''${secret//\'/\\\'}
      cat > ${lib.escapeShellArg apiPath} <<EOF
      api {
          enabled: true
          listen: ${quote "${cfg.doona.listenAddress}:${toString cfg.doona.port}"}
          ${lib.optionalString cfg.doona.enable "ui: ${quote "${cfg.doona.package}"}"}
          secret: '$secret'
          config_write: ${lib.boolToString cfg.doona.configWrite}
      }
      EOF
    ''
  );

  entrySeed = pkgs.writeText "config.dae" ''
    include {
        config.d/*.dae
        api.dae
    }
  '';

  baseFragments = {
    "subscription.dae" = {
      text = "";
    };
    "node.dae" = {
      text = "";
    };
    "group.dae" = {
      text = "";
    };
    "routing.dae" = {
      text = ''
        routing {
            fallback: direct
        }
      '';
    };
    "dns.dae" = {
      text = "";
    };
  };

  fragments = baseFragments // cfg.initialConfigFiles;

  fragmentPath =
    name: fragment:
    if fragment.text != null then pkgs.writeText name fragment.text else fragment.source;

  daeBin = lib.getExe cfg.package;

  TxChecksumIpGenericWorkaround = pkgs.writeShellScript "disable-tx-checksum-ip-generic" ''
    iface=$(${lib.getExe' pkgs.iproute2 "ip"} route | ${lib.getExe' pkgs.gawk "awk"} '/default/ {print $5}')
    ${lib.getExe pkgs.ethtool} -K "$iface" tx-checksum-ip-generic off
  '';
in
{
  # The nixpkgs module declares the same option namespace and configures the
  # same unit; replacing it keeps this module a drop-in for `services.dae`.
  disabledModules = [ "services/networking/dae.nix" ];

  options.services.dae = with lib; {
    enable = mkEnableOption "dae, a Linux high-performance transparent proxy solution based on eBPF";

    package = mkPackageOption pkgs "dae" { };

    configDir = mkOption {
      type = types.path;
      default = "/etc/dae";
      description = ''
        Root of dae's configuration tree. The module creates the managed
        layout here: {file}`config.dae`, {file}`api.dae` and
        {file}`config.d/`.
      '';
    };

    tproxyPort = mkOption {
      type = types.port;
      default = 12345;
      description = "Port dae's transparent proxy listens on (TCP and UDP).";
    };

    wanInterface = mkOption {
      type = types.commas;
      default = "auto";
      example = "eth0, eth1";
      description = "Interfaces carrying this host's own traffic.";
    };

    lanInterface = mkOption {
      type = types.commas;
      default = "";
      example = "eth1, eth2";
      description = "Interfaces receiving forwarded LAN traffic.";
    };

    logLevel = mkOption {
      type = types.str;
      default = "info";
      description = "dae log level.";
    };

    assets = mkOption {
      type = with types; listOf path;
      default = with pkgs; [
        v2ray-geoip
        v2ray-domain-list-community
      ];
      defaultText = literalExpression "with pkgs; [ v2ray-geoip v2ray-domain-list-community ]";
      description = "Assets required to run dae.";
    };

    assetsPath = mkOption {
      type = types.path;
      default = "${genAssetsDrv assets}/share/v2ray";
      defaultText = literalExpression ''
        "''${pkgs.symlinkJoin {
          name = "dae-assets";
          paths = config.services.dae.assets;
        }}/share/v2ray"
      '';
      description = ''
        The path which contains geolocation databases. Overrides
        {option}`services.dae.assets`.
      '';
    };

    openFirewall = mkOption {
      type = types.submodule {
        options = {
          enable = mkEnableOption "opening {option}`port` in the firewall";
          port = mkOption {
            type = types.port;
            description = "Port to open, matching {option}`services.dae.tproxyPort`.";
          };
        };
      };
      default = {
        enable = true;
        port = 12345;
      };
      defaultText = literalExpression "{ enable = true; port = 12345; }";
      description = "Open the transparent proxy port.";
    };

    initialConfigFiles = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            source = mkOption {
              type = types.nullOr types.path;
              default = null;
              description = "Path of the fragment, used instead of {option}`text`.";
            };
            text = mkOption {
              type = types.nullOr types.lines;
              default = null;
              description = "Contents of the fragment, used when no {option}`source` is set.";
            };
          };
        }
      );
      default = { };
      example = literalExpression ''
        {
          "subscription.dae".text = "subscription { main: 'https://example.com/sub' }";
          "routing.dae".source = ./dae/routing.dae;
        }
      '';
      description = ''
        Fragments seeded once into {file}`config.d/` when they do not exist
        yet. Afterwards dae and the web UI own them: changing this option does
        not overwrite an existing file, and deleting the file re-seeds it on the
        next activation. {file}`global.dae`, {file}`api.dae` and
        {file}`config.dae` are managed by the module and cannot be set here.
      '';
    };

    doona = {
      enable = mkEnableOption "the doona web UI and dae's native API" // {
        default = true;
      };
      package = mkPackageOption pkgs "doona-web" { };
      listenAddress = mkOption {
        type = types.str;
        default = "127.0.0.1";
        example = "0.0.0.0";
        description = ''
          Address dae's native API and the doona web UI bind to. A
          non-loopback address requires {option}`services.dae.doona.secret` or
          {option}`services.dae.doona.secretFile`.
        '';
      };
      port = mkOption {
        type = types.port;
        default = 9527;
        description = "Port of dae's native API and the doona web UI.";
      };
      secret = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = ''
          Static bearer token for the native API. Like any Nix option value it
          is stored world-readable in the Nix store; prefer
          {option}`services.dae.doona.secretFile` for a real secret.
        '';
      };
      secretFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          File read when the service starts to fill the native API secret.
          Keeps the token out of the Nix store. Changing its contents needs a
          dae restart.
        '';
      };
      allowAnonymousLoopback = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Allow credential-free access to the API from a loopback listener
          when no secret is set.
        '';
      };
      configWrite = mkEnableOption "configuration writes through the native API (requires a secret)" // {
        default = cfg.doona.secret != null || cfg.doona.secretFile != null;
      };
      openFirewall = mkEnableOption "opening the native API and web UI port in the firewall";
    };

    disableTxChecksumIpGeneric = mkEnableOption "" // {
      description = "See <https://github.com/daeuniverse/dae/issues/43>";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(cfg.doona.secret != null && cfg.doona.secretFile != null);
        message = "services.dae.doona: set either `secret` or `secretFile`, not both.";
      }
      {
        assertion = !cfg.doona.configWrite || cfg.doona.secret != null || cfg.doona.secretFile != null;
        message = "services.dae.doona: config_write requires `secret` or `secretFile`.";
      }
      {
        assertion =
          !cfg.doona.enable
          || isLoopback cfg.doona.listenAddress
          || cfg.doona.secret != null
          || cfg.doona.secretFile != null;
        message = ''
          services.dae.doona: dae refuses a non-loopback native API listener
          without a secret. Set services.dae.doona.secret or bind to loopback.
        '';
      }
      {
        assertion =
          !cfg.doona.enable
          || cfg.doona.secret != null
          || cfg.doona.secretFile != null
          || cfg.doona.allowAnonymousLoopback;
        message = ''
          services.dae.doona: without a secret and with
          allowAnonymousLoopback = false the API cannot authenticate any request.
        '';
      }
      {
        assertion = lib.all (
          name:
          lib.hasSuffix ".dae" name
          && !(builtins.elem name [
            "global.dae"
            "api.dae"
            "config.dae"
          ])
        ) (builtins.attrNames cfg.initialConfigFiles);
        message = ''
          services.dae.initialConfigFiles: names must end in '.dae' and must not
          be global.dae, api.dae or config.dae.
        '';
      }
      {
        assertion = lib.all (fragment: (fragment.source == null) != (fragment.text == null)) (
          builtins.attrValues cfg.initialConfigFiles
        );
        message = "services.dae.initialConfigFiles: set exactly one of `source` or `text` per fragment.";
      }
    ];

    environment.systemPackages = [ cfg.package ];
    systemd.packages = [ cfg.package ];

    environment.etc = {
      "dae/api.dae" = {
        text = apiText;
        mode = "0600";
      };
      "dae/config.d/global.dae" = {
        text = globalText;
        mode = "0600";
      };
    };

    systemd.tmpfiles.rules = [
      "d ${configDir} 0700 root root - -"
      "d ${fragmentDir} 0700 root root - -"
      "C ${entryPath} 0600 root root - ${entrySeed}"
    ]
    ++ lib.mapAttrsToList (
      name: fragment: "C ${fragmentDir}/${name} 0600 root root - ${fragmentPath name fragment}"
    ) fragments;

    networking.firewall = lib.mkIf cfg.openFirewall.enable {
      allowedTCPPorts = [ cfg.openFirewall.port ] ++ lib.optional cfg.doona.openFirewall cfg.doona.port;
      allowedUDPPorts = [ cfg.openFirewall.port ];
    };

    systemd.services.dae = {
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-tmpfiles-setup.service" ];

      # Hash the texts so a secret never ends up in X-Restart-Triggers.
      restartTriggers = [
        (builtins.hashString "sha256" apiText)
        (builtins.hashString "sha256" globalText)
      ];

      serviceConfig = {
        ExecStartPre =
          apiWriter
          ++ [
            ""
            "${daeBin} validate -c ${entryPath}"
          ]
          ++ lib.optional cfg.disableTxChecksumIpGeneric TxChecksumIpGenericWorkaround;
        ExecStart = [
          ""
          "${daeBin} run --disable-timestamp -c ${entryPath}"
        ];
        ExecReload = [
          ""
          "${daeBin} reload $MAINPID"
        ];
        Environment = "DAE_LOCATION_ASSET=${cfg.assetsPath}";
      };
    };
  };
}
