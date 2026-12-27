{
  config,
  den,
  inputs,
  lib,
  ...
}:
let
  name = "phoenix-candidate";
  destination = [
    "legacyPackages"
    "x86_64-linux"
    name
  ];
in
{
  den.hosts.x86_64-linux.${name} = {
    intoAttr = destination;
    users.deepwatrcreatur = { };
  };

  den.aspects.${name} = {
    includes = [ den.aspects.phoenix ];

    nixos = { lib, ... }: {
      imports = [
        {
          # WHY: this fixture is not a Clan machine. Inert paths let the
          # candidate evaluate without reading or decrypting credentials.
          options.clan = lib.mkOption {
            type = lib.types.anything;
            default = { };
          };
          config.clan.core.vars.generators = {
            root-ssh-identity.files.key.path = "/run/secrets/phoenix-candidate/root-ssh-identity/key";
            console-password.files = {
              root.path = "/run/secrets/phoenix-candidate/root-password";
              deepwatrcreatur.path = "/run/secrets/phoenix-candidate/user-password";
            };
            nix-cache-auth.files.attic-token.path = "/run/secrets/phoenix-candidate/attic-token";
            nix-remote-builder.files.key.path = "/run/secrets/phoenix-candidate/remote-builder-key";
            synology-shares.files.credentials.path = "/run/secrets/phoenix-candidate/synology-credentials";
            workstation-user-secrets.files =
              lib.genAttrs
                [
                  "anthropic-api-key"
                  "atuin-key-b64"
                  "bitwarden-data"
                  "deepseek-api-key"
                  "gemini-api-key"
                  "github-token"
                  "grok-api-key"
                  "oauth-creds"
                  "openai-api-key"
                  "opencode-zen-api-key"
                  "openrouter-api-key"
                  "rclone-conf"
                  "z-ai-api-key"
                ]
                (name: {
                  path = "/run/secrets/phoenix-candidate/${name}";
                });
          };
        }
      ];
    };
  };

  den.aspects.user-workstation-whitesur.homeManager.imports = [
    inputs.nix-whitesur-config.homeManagerModules.default
    ../modules/_hm/workstation-desktop/desktop-whitesur.nix
  ];

  perSystem =
    { pkgs, ... }:
    let
      host = lib.getAttrFromPath destination config.flake;
      candidate = host.config;
      clanCandidate = config.flake.nixosConfigurations.phoenix.config;
      home = candidate.home-manager.users.deepwatrcreatur;
      fnox = home.programs.fnox;
      credentialsDirectory = home.home.sessionVariables.WORKSTATION_CREDENTIALS_DIRECTORY;
      inventory = import ../checks/emerald-home-inventory.nix;
      actual = inventory home;
      reference = builtins.fromJSON (builtins.readFile ../checks/phoenix-home-reference.json);
      expected = builtins.fromJSON (builtins.readFile ../checks/phoenix-home-expected-differences.json);
      differences = lib.mapAttrs (category: names: {
        missing = lib.subtractLists names reference.${category};
        extra = lib.subtractLists reference.${category} names;
      }) actual;
    in
    {
      legacyPackages.phoenixHomeInventory = actual;

      checks.phoenix-home-parity =
        if differences == expected then
          pkgs.runCommand "phoenix-home-parity" { } "touch $out"
        else
          throw "Phoenix Home Manager differences changed. Observed: ${builtins.toJSON differences}";

      checks.phoenix-fnox-config =
        let
          credentialDirectory =
            candidate.home-manager.users.deepwatrcreatur.home.sessionVariables.WORKSTATION_CREDENTIALS_DIRECTORY;
          expectedSources = [
            "${credentialDirectory}/github-token"
          ];
          allSeedPaths = lib.concatLists (builtins.attrValues fnox.seedSecretSources);
        in
        if
          fnox.sshIdentity.enable
          && fnox.gitCredentialHelper.enable
          && fnox.seedSecretSources.GITHUB_TOKEN == expectedSources
          && !(lib.any (lib.hasInfix "agenix-user-secrets") allSeedPaths)
          && builtins.hasAttr "GEMINI_API_KEY" fnox.secretDefinitions
          && builtins.hasAttr "ANTHROPIC_API_KEY" fnox.secretDefinitions
          && fnox.wrappedCommands.claude-fnox.secrets != [ ]
          && fnox.wrappedCommands.gemini-fnox.secrets != [ ]
          && !(builtins.hasAttr "credential \"https://github.com\"" home.programs.git.settings)
          && (
            home.programs.git.settings.credential."https://github.com".helper == (
              [ "" ]
              ++
                lib.filter (lib.hasInfix "git-credential-fnox")
                  home.programs.git.settings.credential."https://github.com".helper
            )
          )
        then
          pkgs.runCommand "phoenix-fnox-config" { } "touch $out"
        else
          throw "Phoenix fnox must use its SSH identity, preserve seed precedence, and retain wrapper secret definitions";

      checks.phoenix-candidate =
        assert candidate.networking.hostName == "phoenix";
        assert candidate.system.stateVersion == "25.05";
        assert candidate.boot.loader.limine.enable;
        assert
          candidate.boot.loader.limine.biosDevice
          == "/dev/disk/by-id/nvme-TEAM_TM8FPK002T_TPBF2401080020300197";
        assert candidate.boot.loader.limine.partitionIndex == 3;
        assert candidate.boot.loader.limine.efiInstallAsRemovable;
        assert candidate.boot.loader.limine.biosSupport;
        assert !candidate.boot.loader.efi.canTouchEfiVariables;
        assert
          builtins.sort builtins.lessThan candidate.boot.kernelModules == [
            "amdgpu"
            "atkbd"
            "br_netfilter"
            "bridge"
            "ctr"
            "kvm-amd"
            "loop"
            "veth"
            "xt_nat"
          ];
        assert
          builtins.sort builtins.lessThan candidate.boot.kernelParams == [
            "amdgpu.gfxoff=0"
            "amdgpu.runpm=0"
            "loglevel=4"
            "lsm=landlock,yama,bpf"
            "pcie_aspm=off"
            "root=fstab"
            "usbcore.autosuspend=-1"
          ];
        assert candidate.fileSystems."/".device == "/dev/disk/by-partlabel/disk-main-root";
        assert candidate.fileSystems."/".fsType == "btrfs";
        assert candidate.fileSystems."/boot".device == "/dev/disk/by-partlabel/disk-main-ESP";
        assert candidate.fileSystems."/boot".fsType == "vfat";
        assert candidate.fileSystems."/scratch".device == "/dev/disk/by-label/scratch";
        assert candidate.fileSystems."/data".device == "/dev/disk/by-label/data";
        assert candidate.fileSystems."/cloud".device == "//10.10.11.88/cloud";
        assert candidate.fileSystems."/storage".device == "//10.10.11.88/storage";
        assert lib.all (share: lib.elem "x-systemd.automount" candidate.fileSystems.${share}.options) [
          "/cloud"
          "/storage"
        ];
        assert candidate.networking.networkmanager.enable;
        # WHY: phoenix's NICs share one /16 and the firewall's reverse-path check
        # is strict, so only the port holding the reservation may be managed
        # (machines/phoenix-networking.nix): onboard RTL8125 out, 10G port in.
        assert lib.elem "mac:d8:5e:d3:0a:1b:db" clanCandidate.networking.networkmanager.unmanaged;
        assert
          !(lib.elem "mac:${lib.toLower config.homelab.hosts.phoenix.dhcpReservation.macAddress}"
            clanCandidate.networking.networkmanager.unmanaged);
        assert clanCandidate.networking.networkmanager.ensureProfiles.profiles.pyrite-25g.ethernet.mac-address == "24:8A:07:8D:66:87";
        assert clanCandidate.networking.networkmanager.ensureProfiles.profiles.pyrite-25g.ipv4.address1 == "192.168.80.1/24";
        assert clanCandidate.networking.networkmanager.ensureProfiles.profiles.pyrite-25g.ipv4.never-default == true;
        assert
          candidate.networking.firewall.allowedTCPPorts == [
            22
            631
            3773
            5201
            24800
          ];
        assert candidate.services.tailscale.enable;
        assert candidate.services.printing.enable;
        assert candidate.programs.linuxbrew.enableSystemSetup;
        assert candidate.programs.linuxbrew.owner == "deepwatrcreatur";
        # brew only searches /usr/bin and /bin (modules/aspects/linuxbrew.nix).
        assert lib.all (t: lib.any (l: lib.last l == t) candidate.programs.linuxbrew.compatSymlinks) [
          "/usr/bin/find"
          "/usr/bin/ssh"
          "/usr/bin/locale"
          "/bin/mkdir"
        ];
        assert candidate.programs.niri.enable;
        assert candidate.services.greetd.enable;
        assert candidate.services.omarchy-screen-mirroring.enable;
        assert candidate.services.omarchy-iphone-mirror.enable;
        assert candidate.services.flatpak.enable;
        assert (builtins.head candidate.nix.buildMachines).hostName == "10.10.11.55";
        assert !(lib.any (lib.hasInfix "nix-ci.com") candidate.nix.settings.substituters);
        assert
          candidate.clan.core.vars.generators.nix-cache-auth.files.attic-token.path
          == "/run/secrets/phoenix-candidate/attic-token";
        assert candidate.nix.settings.max-jobs == 4 && candidate.nix.settings.cores == 3;
        assert
          candidate.clan.core.vars.generators.workstation-user-secrets.files.rclone-conf.path
          == "/run/secrets/phoenix-candidate/rclone-conf";
        assert candidate.programs.strata.enable;
        assert home.programs.firefox.enable;
        assert home.programs.google-chrome.enable;
        assert home.programs.youtube-tv.enable && home.xdg.desktopEntries ? youtube-tv;
        assert home.programs.plex-htpc.enable && lib.any (p: (p.pname or "") == "plex-htpc") home.home.packages;
        assert home.programs.htpc-switch.enable
          && lib.all (k: lib.hasSuffix "/bin/htpc-switch" (lib.head home.programs.niri.settings.binds.${k}.action.spawn)) [ "Ctrl+Alt+Tab" "XF86HomePage" ];
        assert lib.hasInfix "--user-agent=Mozilla/5.0 (SMART-TV;" home.xdg.desktopEntries.youtube-tv.exec
          || lib.hasInfix "SMART-TV" (builtins.readFile (lib.getExe (lib.findFirst (p: (p.name or "") == "youtube-tv") null home.home.packages)));
        assert home.programs.linuxbrew.enable;
        assert home.programs.herdr.desktopApp.enable;
        # WHY: Hex dictation starts with niri's graphical session (docs/hex.md).
        assert home.programs.hex.enable && home.programs.hex.autostart;
        assert home.systemd.user.services.hex.Install.WantedBy == [ "graphical-session.target" ];
        assert home.programs.noctalia.enable;
        assert home.programs.vicinae.enable;
        assert fnox.secretDefinitions.DEEPSEEK_API_KEY.provider == "age";
        assert fnox.secretDefinitions.OPENAI_API_KEY.provider == "age";
        assert
          fnox.seedSecretSources.DEEPSEEK_API_KEY == [
            "${credentialsDirectory}/deepseek-api-key"
          ];
        assert
          fnox.seedSecretSources.OPENAI_API_KEY == [
            "${credentialsDirectory}/openai-api-key"
          ];
        builtins.seq candidate.system.build.toplevel.drvPath (
          pkgs.runCommand "phoenix-candidate" { } "touch $out"
        );

      checks.phoenix-clan-candidate =
        assert config.homelab.hosts.phoenix.migrated;
        assert builtins.hasAttr "phoenix" config.flake.clan.inventory.machines;
        assert clanCandidate.networking.hostName == "phoenix";
        assert clanCandidate.system.stateVersion == "25.05";
        assert clanCandidate.boot.loader.limine.enable;
        assert
          clanCandidate.boot.loader.limine.biosDevice
          == "/dev/disk/by-id/nvme-TEAM_TM8FPK002T_TPBF2401080020300197";
        assert clanCandidate.fileSystems."/cloud".device == "//10.10.11.88/cloud";
        assert clanCandidate.fileSystems."/storage".device == "//10.10.11.88/storage";
        pkgs.runCommand "phoenix-clan-candidate" { } "touch $out";
    };
}
