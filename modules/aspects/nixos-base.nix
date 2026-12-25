# Baseline NixOS configuration shared by all fleet hosts.
# Ported from unified den/aspects/nixos-base.nix, folding in the initial base aspect.
{ config, den, ... }:
let
  # The Attic cache runs on emerald.
  cacheAddress = config.homelab.hosts.emerald.addresses.ip;
in
{
  den.aspects.nixos-base = {
    includes = [
      den.aspects.home-manager-users
      den.aspects.fleet-metrics
    ];

    nixos =
      { config, lib, options, pkgs, ... }:
      let
        # WHY: router-role configures its own wait-online (all router links).
        isRouter = options ? routerRole;
        usesNetworkManager = config.networking.networkmanager.enable;
      in
      {
        # WHY: clan-core's recommended defaults disable both wait-online services
        # ("online" is a broken concept), so network-online.target is reached
        # before the LAN is up and every unit ordered after it races the network
        # (attic-init, iperf3, Flathub units, CIFS automounts). Make it mean
        # "a link has a routable IPv4 address" again, using whichever stack
        # manages the links: NetworkManager where enabled (networkd manages
        # nothing there), networkd otherwise. Priority 60 beats clan's plain
        # assignment and yields to router-role's mkForce (nch-qw9,
        # docs/architecture.md#gaps-and-how-we-fill-them).
        systemd.network.wait-online = lib.mkIf (!isRouter && !usesNetworkManager) {
          enable = lib.mkOverride 60 true;
          anyInterface = true;
          timeout = 30;
          extraArgs = [
            "--ipv4"
            "--operational-state=routable"
          ];
        };
        systemd.services.NetworkManager-wait-online = lib.mkIf (!isRouter && usesNetworkManager) {
          enable = lib.mkOverride 60 true;
          # WHY: upstream's unit sets NM_ONLINE_TIMEOUT=60; match networkd's 30 s.
          environment.NM_ONLINE_TIMEOUT = "30";
        };

        imports = [
          ../_nixos/fish-interactive-bash-login.nix
          ../_nixos/dev-tools.nix
          ../_nixos/nix-tools.nix
          ../_nixos/utility-packages.nix
        ];

        time.timeZone = lib.mkDefault "America/Toronto";
        i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
        i18n.extraLocales = [
          "en_US.UTF-8/UTF-8"
          "en_CA.UTF-8/UTF-8"
        ];

        services.openssh.enable = true;
        # WHY: operators log in with SSH keys only and have no password, so
        # wheel must not need one (same policy as unified's hosts).
        security.sudo.wheelNeedsPassword = false;

        nixpkgs.config.allowUnfree = true;

        nix.settings = {
          experimental-features = [
            "nix-command"
            "flakes"
            "impure-derivations"
            "ca-derivations"
            "pipe-operators"
          ];

          download-buffer-size = 1048576000;
          http-connections = 50;
          max-jobs = "auto";
          cores = 0;
          builders-use-substitutes = true;
          keep-outputs = true;
          keep-derivations = true;

          show-trace = true;
          warn-dirty = false;
          flake-registry = "";

          trusted-users = [
            "root"
            "@wheel"
          ];

          substituters = [
            "http://attic-cache:5001/cache-local"
            # WHY: by address too, for when LAN DNS is down.
            "http://${cacheAddress}:5001/cache-local"
            "https://cache.nixos.org"
            "https://cache.numtide.com"
            "https://nix-community.cachix.org/"
            "https://hyprland.cachix.org/"
          ];

          trusted-public-keys = [
            "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
            "cache-local:pTXNNDRUFiGxQZmx7SAN4Pl82mDrZcbVq7H5nyFXfM8="
            "cache-local:GozZz7XFsUZ7xI5o/Q36JA/BFfjzONWOjiqC+zAhp2g="
            "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
            "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
            "hyprland.cachix.org-1:a7pgxzMz7+chwVL3/pzj6jIBMioiJM7ypFP8PwtkuGc="
          ];

          # Console passwords: the console-password aspect, included per
          # clan host (it declares clan vars, so not here).
        };

        programs.fish.enable = true;

        # WHY: only pushes go over SSH. Hosts without outbound keys (routers)
        # must still clone public repos over HTTPS.
        environment.etc."gitconfig".text = ''
          [url "ssh://git@github.com/"]
            pushInsteadOf = https://github.com/
          [url "https://github.com/Homebrew/"]
            pushInsteadOf = https://github.com/Homebrew/
        '';

        programs.nh = {
          enable = true;
          clean.enable = true;
          clean.extraArgs = "--keep-since 4d --keep 3";
        };

        services.fstrim = {
          enable = lib.mkDefault true;
          interval = lib.mkDefault "weekly";
        };

        services.earlyoom = {
          enable = true;
          freeMemThreshold = 5;
          freeSwapThreshold = 10;
          enableNotifications = false;
          extraArgs = [
            "--avoid"
            "^(sshd)$"
          ];
        };

        zramSwap.enable = lib.mkDefault true;
      };
  };

  # WHY: hosts written against the spike's `base` aspect keep evaluating.
  den.aspects.base = den.aspects.nixos-base;
}
