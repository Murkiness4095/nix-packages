# dae's native API can serve doona as its web UI. This module replaces the
# nixpkgs `services.dae` module (it disables it) and keeps its option surface,
# adding the panel and keeping secrets out of the Nix store by loading the
# configuration as systemd credentials.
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
  assets = cfg.assets;
  genAssetsDrv =
    paths:
    pkgs.symlinkJoin {
      name = "dae-assets";
      inherit paths;
    };

  isLoopback = address: address == "::1" || lib.hasPrefix "127." address;

  quote = value: "'" + builtins.replaceStrings [ "'" ] [ "\\'" ] value + "'";

  apiConfig = pkgs.writeText "api.dae" ''
    api {
        enabled: true
        listen: ${quote "${cfg.doona.listenAddress}:${toString cfg.doona.port}"}
        ${
          if cfg.doona.secret != null then
            "secret: ${quote cfg.doona.secret}"
          else
            lib.optionalString cfg.doona.allowAnonymousLoopback "allow_anonymous_loopback: true"
        }
        ui: ${quote "${cfg.doona.package}"}
    }
  '';

  userConfig = if cfg.config != null then pkgs.writeText "user.dae" cfg.config else cfg.configFile;

  entryConfig = pkgs.writeText "config.dae" ''
    include {
        ${lib.optionalString (userConfig != null) "'user.dae'"}
        ${lib.optionalString cfg.doona.enable "'api.dae'"}
    }
  '';

  daeBin = lib.getExe cfg.package;

  TxChecksumIpGenericWorkaround = pkgs.writeShellScript "disable-tx-checksum-ip-generic" ''
    iface=$(${lib.getExe' pkgs.iproute2 "ip"} route | ${lib.getExe' pkgs.gawk "awk"} '/default/ {print $5}')
    ${lib.getExe pkgs.ethtool} -K "$iface" tx-checksum-ip-generic off
  '';

  hasApiBlock =
    text:
    text != null
    && lib.any (line: builtins.match "[[:space:]]*api[[:space:]]*\\{.*" line != null) (
      lib.splitString "\n" text
    );
in
{
  # The nixpkgs module declares the same option namespace and configures the
  # same unit; replacing it keeps this module a drop-in for `services.dae`.
  disabledModules = [ "services/networking/dae.nix" ];

  options.services.dae = with lib; {
    enable = mkEnableOption "dae, a Linux high-performance transparent proxy solution based on eBPF";

    package = mkPackageOption pkgs "dae" { };

    assets = mkOption {
      type = with types; listOf path;
      default = with pkgs; [
        v2ray-geoip
        v2ray-domain-list-community
      ];
      defaultText = literalExpression "with pkgs; [ v2ray-geoip v2ray-domain-list-community ]";
      description = ''
        Assets required to run dae.
      '';
    };

    assetsPath = mkOption {
      type = types.str;
      default = "${genAssetsDrv assets}/share/v2ray";
      defaultText = literalExpression ''
        (symlinkJoin {
            name = "dae-assets";
            paths = assets;
        })/share/v2ray
      '';
      description = ''
        The path which contains geolocation database.
        This option will override `assets`.
      '';
    };

    openFirewall = mkOption {
      type = types.submodule {
        options = {
          enable = mkEnableOption "opening {option}`port` in the firewall";
          port = mkOption {
            type = types.port;
            description = ''
              Port to be opened. Consist with field `tproxy_port` in config file.
            '';
          };
        };
      };
      default = {
        enable = true;
        port = 12345;
      };
      defaultText = literalExpression ''
        {
          enable = true;
          port = 12345;
        }
      '';
      description = "Open the firewall port.";
    };

    configFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      example = "/path/to/your/config.dae";
      description = ''
        The path of dae config file, end with `.dae`.
        It is loaded at service start, so secrets in it do not enter the Nix store.
      '';
    };

    config = mkOption {
      type = types.nullOr types.lines;
      default = null;
      description = ''
        WARNING: This option stores your config unencrypted, world-readable in
        the Nix store. Prefer {option}`configFile` for secrets.

        Config text for dae.
        See <https://github.com/daeuniverse/dae/blob/main/example.dae>.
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
          non-loopback address requires {option}`services.dae.doona.secret`.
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
          Static bearer token for the native API. Required for a non-loopback
          listener. Like any Nix option value it is stored world-readable in
          the Nix store; use {option}`services.dae.configFile` if that matters.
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
      openFirewall = mkEnableOption "opening the native API and web UI port in the firewall";
    };

    disableTxChecksumIpGeneric = mkEnableOption "" // {
      description = "See <https://github.com/daeuniverse/dae/issues/43>";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !(cfg.config != null && cfg.configFile != null);
        message = "Option `config` and `configFile` could not be set at the same time.";
      }
      {
        assertion = !(cfg.config == null && cfg.configFile == null);
        message = "Either `config` or `configFile` should be set.";
      }
      {
        assertion = !cfg.doona.enable || isLoopback cfg.doona.listenAddress || cfg.doona.secret != null;
        message = ''
          services.dae.doona: dae refuses a non-loopback native API listener
          without a secret. Set services.dae.doona.secret or bind to loopback.
        '';
      }
      {
        assertion = !cfg.doona.enable || cfg.doona.secret != null || cfg.doona.allowAnonymousLoopback;
        message = ''
          services.dae.doona: without a secret and with
          allowAnonymousLoopback = false the API cannot authenticate any request.
        '';
      }
      {
        assertion = !cfg.doona.enable || !(hasApiBlock cfg.config);
        message = ''
          services.dae.config defines its own `api` block, but
          services.dae.doona generates one. Remove it from `config`, move it to
          `configFile`, or disable services.dae.doona.
        '';
      }
    ];

    environment.systemPackages = [ cfg.package ];
    systemd.packages = [ cfg.package ];

    networking.firewall = lib.mkIf cfg.openFirewall.enable {
      allowedTCPPorts = [ cfg.openFirewall.port ] ++ lib.optional cfg.doona.openFirewall cfg.doona.port;
      allowedUDPPorts = [ cfg.openFirewall.port ];
    };

    systemd.services.dae = {
      wantedBy = [ "multi-user.target" ];

      restartTriggers = [
        entryConfig
        apiConfig
      ]
      ++ lib.optional (cfg.config != null) userConfig;

      serviceConfig = {
        # dae resolves `include` paths inside the entry config's directory, so
        # the entry and every included file are placed together in the
        # credential directory.
        LoadCredential = [
          "config.dae:${entryConfig}"
        ]
        ++ lib.optional cfg.doona.enable "api.dae:${apiConfig}"
        ++ lib.optional (userConfig != null) "user.dae:${userConfig}";

        ExecStartPre = [
          ""
          "${daeBin} validate -c \${CREDENTIALS_DIRECTORY}/config.dae"
        ]
        ++ lib.optional cfg.disableTxChecksumIpGeneric TxChecksumIpGenericWorkaround;

        ExecStart = [
          ""
          "${daeBin} run --disable-timestamp -c \${CREDENTIALS_DIRECTORY}/config.dae"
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
