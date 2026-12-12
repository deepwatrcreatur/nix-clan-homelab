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
          # WHY: run the shipped snippet against a scratch $HOME.
          atticScript = pkgs.writeText "${hostName}-attic-config.sh" (
            builtins.replaceStrings [ "/root/" ] [ "$HOME/" ] atticActivation.data
          );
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
        # nch-oyl8: a linked config.toml made every activation after the first
        # stop at checkLinkTargets; activation alone owns the rendered file.
        assert lib.assertMsg (!home.home.file.".config/attic/config.toml".enable)
          "${hostName}: attic config.toml must not be linked by Home Manager";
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

            # Exercise the real attic-config snippet against scratch homes.
            render() {
              HOME="$1" bash -eu ${atticScript}
            }
            cfg=.config/attic/config.toml

            # Fresh host, no token: nothing is written.
            mkdir -p fresh
            render "$PWD/fresh"
            test ! -e "fresh/$cfg"

            # Missing token: the prior config survives untouched.
            mkdir -p kept/.config/attic
            echo prior > "kept/$cfg"
            render "$PWD/kept"
            test "$(cat "kept/$cfg")" = prior
            test -z "$(ls kept/.config/attic | grep tmp || true)"

            # Dry run with a token: nothing is created.
            mkdir -p dry/.config/sops
            printf 'sekret' > dry/.config/sops/attic-client-token
            DRY_RUN=1 render "$PWD/dry"
            test ! -e dry/.config/attic

            # Token present: a regular 0600 file with no placeholders left.
            mkdir -p tok/.config/attic tok/.config/sops
            echo prior > "tok/$cfg"
            printf 'sekret' > tok/.config/sops/attic-client-token
            render "$PWD/tok"
            test -f "tok/$cfg" && test ! -L "tok/$cfg"
            test "$(stat -c %a "tok/$cfg")" = 600
            grep -q sekret "tok/$cfg"
            ! grep -q '@NIX_ATTIC' "tok/$cfg"

            touch "$out"
          '';
    in
    {
      checks.pve-strix-home-parity = mkProxmoxHomeCheck "pve-strix";
      checks.pve-rog-home-parity = mkProxmoxHomeCheck "pve-rog";
    };
}
