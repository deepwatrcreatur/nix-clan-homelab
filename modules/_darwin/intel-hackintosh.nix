# One Intel hackintosh workstation (nix-darwin + Home Manager).
# modules/darwin-hosts.nix builds it for every x86_64-darwin inventory host;
# docs/intel-macs.md explains the pins and the bootstrap.
{ inputs, homelab, name }:
let
  inherit (homelab) domain hosts;
  inherit (hosts.${name}) sshUser system;
in
{ lib, pkgs, ... }: {
  imports = [
    inputs.home-manager.darwinModules.home-manager
    (import ./homebrew.nix { inherit (inputs) nix-homebrew; })
    ./macos-defaults.nix
    ./mach-port-monitor.nix
    ./rsync-enhanced.nix
    ./attic-cache.nix
  ];
  nixpkgs.hostPlatform = system;
  nixpkgs.config.allowDeprecatedx86_64Darwin = true;
  nixpkgs.config.allowUnfree = true;
  # WHY: builds llm-agents' packages against this nixpkgs; its own
  # package set has no x86_64-darwin.
  nixpkgs.overlays = [
    inputs.llm-agents.overlays.shared-nixpkgs
    # UPSTREAM: llm-agents' herdr and herdr-core take installAgentSkills, a
    # setup hook newer than nixpkgs 26.05; build it here from llm-agents'
    # own nixpkgs until 26.05 has it.
    (final: prev: {
      installAgentSkills =
        prev.installAgentSkills or (final.makeSetupHook { name = "install-agent-skills"; }
          "${inputs.llm-agents.inputs.nixpkgs}/pkgs/by-name/in/installAgentSkills/setup-hook.sh");
    })
  ];
  services.tailscale.enable = true;
  # UPSTREAM: nix-darwin's services.tailscale links /etc/resolver/ts.net into
  # /etc/static -> /nix/store, which Go 1.24+ os.OpenRoot in tailscaled rejects
  # ("openat ts.net: path escapes from parent"); tailscaled writes its own
  # regular /etc/resolver/<tailnet>.ts.net file directly (nch-sny.126).
  environment.etc."resolver/ts.net".enable = lib.mkForce false;
  networking.hostName = name;
  # WHY: macOS apps (including Rex and Time Machine) read ComputerName rather
  # than HostName/LocalHostName, otherwise defaulting to "<User>'s iMac".
  networking.computerName = name;
  system.primaryUser = sshUser;
  system.stateVersion = 7;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  # GOTCHA: Nix 2.34.9 (the 26.05 default) dies with SIGILL evaluating this
  # flake on Intel macOS (hardened libc++ trap in LRUCache, from
  # position-to-line lookups); its daemon workers crash too.
  nix.package = pkgs.nixVersions.nix_2_35;
  nix.registry.nixpkgs.flake = inputs.nixpkgs-darwin;
  nix.nixPath = [ "nixpkgs=${inputs.nixpkgs-darwin}" ];

  programs.fish.enable = true;

  services.rsync-enhanced = {
    enable = true;
    logRetentionDays = 7;
    enableMonitoring = true;
  };
  environment.systemPackages = [
    # WHY: nix-lazyrsync's flake-utils systems omit x86_64-darwin.
    (pkgs.callPackage "${inputs.nix-lazyrsync}/package.nix" { })
  ];
  users.users.${sshUser} = {
    home = "/Users/${sshUser}";
    shell = pkgs.fish;
  };

  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.users.${sshUser} = { config, lib, ... }:
  let
    # WHY: Current nix-index-database releases omit Intel macOS.
    intelIndex = pkgs.fetchurl {
      url = "https://github.com/nix-community/nix-index-database/releases/download/2026-07-05-062608/index-x86_64-darwin-small";
      hash = "sha256-mk6jZGYmHI8U++TQpVV6KDYtkoqMH/Sq8VZYgunZ8so=";
    };
    nasAddress = hosts.synology-dsm.addresses.ip;
    mountShares = pkgs.writeShellScriptBin "mount-homelab-shares" ''
      set -e
      if [ "${"$"}{1:-}" = "--wait-for-network" ]; then
        for attempt in 1 2 3 4 5 6; do
          if /usr/bin/nc -G 2 -z ${nasAddress} 445; then
            break
          fi
          if [ "$attempt" -eq 6 ]; then
            exit 1
          fi
          /bin/sleep 5
        done
      fi
      for share in cloud storage; do
        if ! /sbin/mount | /usr/bin/grep -Fq " on /Volumes/$share (smbfs"; then
          /usr/bin/open "smb://${nasAddress}/$share"
        fi
      done
    '';
  in {
    imports = [
      ../_hm/emerald-shell/atuin.nix
      ../_hm/emerald-shell/fd-enhanced.nix
      ../_hm/emerald-shell/fish.nix
      ../_hm/emerald-shell/nushell.nix
      ../_hm/emerald-shell/ripgrep-enhanced.nix
      ../_hm/emerald-shell/starship.nix
      ../_hm/emerald-shell/tmux-enhanced.nix
      ../_hm/workstation-desktop/fastfetch.nix
      # WHY: herdr's install script rejects Intel Macs, but its flake
      # builds x86_64-darwin from source; herdr-app comes from the overlay.
      (import ./intel-workstation-home.nix { inherit inputs; })
      (import ../_hm/emerald-shell/ssh.nix { inherit domain hosts; })
    ];

    home.stateVersion = "25.11";
    home.file.".cache/nix-index/files".source = intelIndex;
    home.packages = with pkgs; [
      age bottom btop chezmoi comma curl delta difftastic dig diskus dua dust
      fd file gdu glow go gping grc htop iperf3 jless jq just lsd ncdu
      neovim nix-index nmap ouch python3 ripgrep rsync shellcheck sshs stow
      wget worktrunk xh yamllint yq zellij
      mountShares
    ];
    launchd.agents.mount-homelab-shares = {
      enable = true;
      config = {
        ProgramArguments = [ "${mountShares}/bin/mount-homelab-shares" "--wait-for-network" ];
        RunAtLoad = true;
        LimitLoadToSessionType = "Aqua";
      };
    };
    programs = {
      # WHY: Fish started from an existing terminal may inherit a PATH
      # without the per-user profile needed by the fzf and Atuin hooks.
      fish.shellInit = lib.mkBefore ''
        fish_add_path --path --prepend --move ${config.home.profileDirectory}/bin
      '';
      nushell.envFile.text = lib.mkAfter ''
        $env.PATH = ($env.PATH | prepend "${config.home.profileDirectory}/bin" | uniq)
      '';
      home-manager.enable = true;
      fastfetch-custom.enable = true;
      bat.enable = true;
      eza.enable = true;
      fzf.enable = true;
      git.enable = true;
      helix = {
        enable = true;
        settings = {
          inherit (import ../_hm/emerald-shell/helix/settings.nix) theme;
          editor.true-color = true;
        };
      };
      zoxide.enable = true;
    };
  };
}
