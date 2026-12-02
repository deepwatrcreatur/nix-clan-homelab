{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      emeraldIp = config.homelab.hosts.emerald.addresses.ip;
      mkProxmoxHomeCheck =
        hostName:
        let
          homeConfig = config.flake.homeConfigurations."root@${hostName}";
          home = homeConfig.config;
          packageNames = map (p: p.pname or p.name) home.home.packages;
          activationPackage = homeConfig.activationPackage;
          dryRunGuard = home.home.activation.ensureDryRunVariable.data;
          secretsActivation = home.home.activation.userSecretsActivation;
          atticActivation = home.home.activation.attic-config;
          remoteBuilderActivation = home.home.activation.setupRemoteBuilder;
        in
        assert lib.assertMsg (home.home.username == "root") "${hostName}: username must be root";
        assert lib.assertMsg (home.home.homeDirectory == "/root") "${hostName}: homeDirectory must be /root";
        assert lib.assertMsg (lib.all (p: lib.elem p packageNames) [ "helix" "proxmenux" "rsync" "just" "sops" ])
          "${hostName}: missing required Proxmox root packages";
        assert lib.assertMsg home.programs.attic-client.enable "${hostName}: attic-client must be enabled";
        assert lib.assertMsg (dryRunGuard == ":") "${hostName}: ensureDryRunVariable guard changed";
        assert lib.assertMsg (lib.elem "writeBoundary" secretsActivation.after)
          "${hostName}: userSecretsActivation must run after writeBoundary";
        assert lib.assertMsg (lib.elem "linkGeneration" atticActivation.after)
          "${hostName}: attic-config must run after linkGeneration";
        assert lib.assertMsg (lib.elem "userSecretsActivation" atticActivation.after)
          "${hostName}: attic-config must run after userSecretsActivation";
        assert lib.assertMsg (lib.elem "userSecretsActivation" remoteBuilderActivation.after)
          "${hostName}: setupRemoteBuilder must run after userSecretsActivation";
        assert lib.assertMsg (lib.hasInfix "config_template=" atticActivation.data)
          "${hostName}: attic-config must render from config_template";
        assert lib.assertMsg (lib.hasInfix "umask 077" atticActivation.data && lib.hasInfix "chmod 600" atticActivation.data)
          "${hostName}: attic-config must restrict permissions to 0600";
        assert lib.assertMsg (lib.hasInfix emeraldIp remoteBuilderActivation.data)
          "${hostName}: setupRemoteBuilder must target emerald (${emeraldIp})";
        assert lib.assertMsg (lib.hasInfix "nix-daemon.sh" home.programs.bash.initExtra)
          "${hostName}: bash initExtra must source nix-daemon.sh";
        assert lib.assertMsg (lib.hasInfix "nix-daemon.fish" home.programs.fish.shellInit)
          "${hostName}: fish shellInit must source nix-daemon.fish";
        pkgs.runCommand "${hostName}-home-parity"
          {
            nativeBuildInputs = [ activationPackage ];
          }
          ''
            test -x ${activationPackage}/activate
            touch "$out"
          '';
    in
    {
      checks.pve-strix-home-parity = mkProxmoxHomeCheck "pve-strix";
      checks.pve-rog-home-parity = mkProxmoxHomeCheck "pve-rog";
    };
}
