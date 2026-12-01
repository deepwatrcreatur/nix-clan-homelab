# WHY: Declarative multi-container stack module on Podman OCI backend, ported from
# unified's modules/nixos/container-stack.nix (nch-sny.15).
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    attrValues
    flatten
    literalExpression
    mapAttrs
    mapAttrsToList
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    ;

  cfg = config.services.containerStacks;
  builtinNetworks = [
    "bridge"
    "host"
    "none"
  ];

  mkNetworkService =
    name:
    if builtins.elem name builtinNetworks then
      { }
    else
      {
        "podman-network-${name}" = {
          description = "Podman network: ${name}";
          after = [ "network.target" ];
          before = [ "podman.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.runtimeShell} -c '${pkgs.podman}/bin/podman network exists ${name} || ${pkgs.podman}/bin/podman network create ${name}'";
            ExecStop = "${pkgs.podman}/bin/podman network rm -f ${name}";
          };
        };
      };

  stackToContainers =
    _stackName: stackCfg:
    mapAttrs (containerName: containerCfg: {
      inherit (containerCfg) image;
      ports = containerCfg.ports or [ ];
      volumes = containerCfg.volumes or [ ];
      environment = containerCfg.environment or { };
      environmentFiles =
        (containerCfg.environmentFiles or [ ]) ++ (map (secret: secret.path) (attrValues stackCfg.secrets));
      extraOptions = (containerCfg.extraOptions or [ ]) ++ [
        "--network=${stackCfg.network}"
        "--pull=newer"
      ];
      dependsOn = containerCfg.dependsOn or [ ];
      autoStart = containerCfg.autoStart or true;
      user = containerCfg.user or null;
      workdir = containerCfg.workdir or null;
      cmd = containerCfg.cmd or [ ];
      entrypoint = containerCfg.entrypoint or null;
      hostname = containerCfg.hostname or containerName;
      labels = containerCfg.labels or { };
      log-driver = containerCfg.log-driver or "journald";
    }) stackCfg.containers;
in
{
  options.services.containerStacks = mkOption {
    type = types.attrsOf (
      types.submodule (
        { name, ... }:
        {
          options = {
            enable = mkEnableOption "this container stack" // {
              default = true;
            };

            network = mkOption {
              type = types.str;
              default = name;
              description = "Network name for this stack (defaults to stack name).";
            };

            containers = mkOption {
              type = types.attrsOf (
                types.submodule {
                  options = {
                    image = mkOption {
                      type = types.str;
                      description = "Container image (with optional tag).";
                    };
                    ports = mkOption {
                      type = types.listOf types.str;
                      default = [ ];
                      description = "Port mappings (host:container).";
                    };
                    volumes = mkOption {
                      type = types.listOf types.str;
                      default = [ ];
                      description = "Volume mappings (host:container).";
                    };
                    environment = mkOption {
                      type = types.attrsOf types.str;
                      default = { };
                      description = "Environment variables.";
                    };
                    environmentFiles = mkOption {
                      type = types.listOf types.str;
                      default = [ ];
                      description = "Environment files (for container-scoped secrets).";
                    };
                    extraOptions = mkOption {
                      type = types.listOf types.str;
                      default = [ ];
                      description = "Extra podman options.";
                    };
                    dependsOn = mkOption {
                      type = types.listOf types.str;
                      default = [ ];
                      description = "Container dependencies (will start after these).";
                    };
                    autoStart = mkOption {
                      type = types.bool;
                      default = true;
                      description = "Whether to start container automatically.";
                    };
                    user = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "User to run container as.";
                    };
                    workdir = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "Working directory in container.";
                    };
                    cmd = mkOption {
                      type = types.listOf types.str;
                      default = [ ];
                      description = "Command to run (overrides CMD).";
                    };
                    entrypoint = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "Entrypoint override.";
                    };
                    hostname = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      description = "Container hostname (defaults to container name).";
                    };
                    labels = mkOption {
                      type = types.attrsOf types.str;
                      default = { };
                      description = "Container labels.";
                    };
                    log-driver = mkOption {
                      type = types.str;
                      default = "journald";
                      description = "Logging driver.";
                    };
                  };
                }
              );
              description = "Containers in this stack.";
            };

            secrets = mkOption {
              type = types.attrsOf (
                types.submodule {
                  options = {
                    path = mkOption {
                      type = types.str;
                      description = "Runtime path to secret env file (e.g. Clan var path).";
                    };
                  };
                }
              );
              default = { };
              description = "Secret env files mounted in all containers in this stack.";
            };

            directories = mkOption {
              type = types.listOf (
                types.submodule {
                  options = {
                    path = mkOption {
                      type = types.str;
                      description = "Directory path to create.";
                    };
                    mode = mkOption {
                      type = types.str;
                      default = "0755";
                      description = "Directory permissions.";
                    };
                    user = mkOption {
                      type = types.str;
                      default = "root";
                      description = "Directory owner.";
                    };
                    group = mkOption {
                      type = types.str;
                      default = "root";
                      description = "Directory group.";
                    };
                  };
                }
              );
              default = [ ];
              description = "Persistent directories to create via systemd-tmpfiles.";
            };

            firewall = mkOption {
              type = types.submodule {
                options = {
                  allowedTCPPorts = mkOption {
                    type = types.listOf types.port;
                    default = [ ];
                    description = "TCP ports to open in firewall.";
                  };
                  allowedUDPPorts = mkOption {
                    type = types.listOf types.port;
                    default = [ ];
                    description = "UDP ports to open in firewall.";
                  };
                };
              };
              default = { };
              description = "Firewall configuration for this stack.";
            };
          };
        }
      )
    );
    default = { };
    description = "Declarative multi-container stacks on Podman.";
    example = literalExpression "{ plex = { network = \"host\"; containers.plex.image = \"plexinc/pms-docker:latest\"; }; }";
  };

  config = mkIf (cfg != { }) (mkMerge [
    {
      systemd.services = mkMerge (
        (mapAttrsToList (_stackName: stackCfg: mkIf stackCfg.enable (mkNetworkService stackCfg.network)) cfg)
        ++ (flatten (
          mapAttrsToList (
            _stackName: stackCfg:
            if stackCfg.enable && !(builtins.elem stackCfg.network builtinNetworks) then
              mapAttrsToList (containerName: _: {
                "podman-${containerName}" = {
                  after = [ "podman-network-${stackCfg.network}.service" ];
                  requires = [ "podman-network-${stackCfg.network}.service" ];
                };
              }) stackCfg.containers
            else
              [ ]
          ) cfg
        ))
      );
    }

    {
      virtualisation.oci-containers.containers = mkMerge (
        mapAttrsToList (stackName: stackCfg: mkIf stackCfg.enable (stackToContainers stackName stackCfg)) cfg
      );
    }

    {
      systemd.tmpfiles.rules = flatten (
        mapAttrsToList (
          _stackName: stackCfg:
          if stackCfg.enable then
            map (dir: "d ${dir.path} ${dir.mode} ${dir.user} ${dir.group} -") stackCfg.directories
          else
            [ ]
        ) cfg
      );
    }

    {
      networking.firewall = {
        allowedTCPPorts = flatten (
          mapAttrsToList (
            _stackName: stackCfg: if stackCfg.enable then stackCfg.firewall.allowedTCPPorts else [ ]
          ) cfg
        );
        allowedUDPPorts = flatten (
          mapAttrsToList (
            _stackName: stackCfg: if stackCfg.enable then stackCfg.firewall.allowedUDPPorts else [ ]
          ) cfg
        );
      };
    }
  ]);
}
