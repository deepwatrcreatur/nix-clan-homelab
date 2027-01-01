{
  config,
  den,
  inputs,
  lib,
  ...
}:
let
  name = "emerald-home-eval";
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
    includes = with den.aspects; [
      nixos-base
      home-manager-users
      desktop-media-players
      workstation-herdr-mobile
    ];
    provides.deepwatrcreatur.includes = with den.aspects; [
      user-workstation-shell
      user-workstation-developer
      user-rom
      user-workstation-desktop
      user-workstation-plasma
    ];
    provides.deepwatrcreatur.homeManager.home.stateVersion = "25.11";
    nixos = {
      fileSystems."/" = {
        device = "/dev/vda";
        fsType = "btrfs";
      };
      boot.loader.grub.enable = false;
      system.stateVersion = "25.05";
    };
  };

  perSystem =
    { pkgs, ... }:
    let
      host = lib.getAttrFromPath destination config.flake;
      inventory = import ../checks/emerald-home-inventory.nix;
      home = host.config.home-manager.users.deepwatrcreatur;
      actual = inventory home;
      inherit (import ./_hm/emerald-shell/github-identity.nix) identityFile;
      github = home.programs.ssh.settings."github.com".data;
      # nch-bnh: each switch keeps the one legacy SSH option it needs.
      switchSsh = name: home.programs.ssh.settings.${name}.data;
      operator = host.config.users.users.deepwatrcreatur;
      core = home.systemd.user.services.herdr-core;
      readJSON = path: builtins.fromJSON (builtins.readFile path);
      reference = readJSON ../checks/emerald-home-reference.json;
      expected = readJSON ../checks/emerald-home-expected-differences.json;
      differences = lib.mapAttrs (category: names: {
        missing = lib.subtractLists names reference.${category};
        extra = lib.subtractLists reference.${category} names;
      }) actual;
    in
    {
      legacyPackages.emeraldHomeInventory = actual;
      checks.emerald-switch-ssh =
        # WHY: synology.* is the router's Caddy in DNS; ssh must reach the DSM VM.
        assert (switchSsh "synology-dsm dsm synology").HostName == config.homelab.hosts.synology-dsm.addresses.ip;
        assert (switchSsh "sw-cisco-sg300-52p").KexAlgorithms == "+diffie-hellman-group-exchange-sha1";
        assert (switchSsh "sw-hp-2910al-48g-poe").KexAlgorithms == "+diffie-hellman-group14-sha1";
        assert (switchSsh "sw-yuanley-ys100-0008ms").HostKeyAlgorithms == "+ssh-rsa";
        assert (switchSsh "sw-cisco-sg300-52p").HostName == config.homelab.hosts.sw-cisco-sg300-52p.addresses.ip;
        pkgs.runCommand "emerald-switch-ssh" { } "touch $out";
      checks.emerald-home-parity =
        if differences == expected then
          pkgs.runCommand "emerald-home-parity" { } "touch $out"
        else
          throw "Emerald Home Manager differences changed. Observed: ${builtins.toJSON differences}";
      checks.emerald-github-ssh =
        if home.programs.ssh.enable
          && github.IdentityFile == identityFile
          && github.IdentitiesOnly
          && home.programs.git.settings.user.signingkey == "${identityFile}.pub"
          && home.programs.git.settings.gpg.format == "ssh"
          && home.programs.git.settings.commit.gpgsign
          && lib.elem "git-ssh-doctor" actual.packages
        then pkgs.runCommand "emerald-github-ssh" { } "touch $out"
        else throw "Emerald GitHub SSH and Git signing must use the configured workstation key";
      # SECURITY: claude-fnox passes an API key, so it must run the store build
      # unless the home opts in to the user-writable npm copy.
      checks.emerald-claude-fnox-launcher =
        let
          launcher = home.programs.fnox.wrappedCommands.claude-fnox.command;
          optedIn =
            (host.extendModules {
              modules = [
                { home-manager.users.deepwatrcreatur.programs.fnox.claudeFromNpm = true; }
              ];
            }).config.home-manager.users.deepwatrcreatur.programs.fnox.wrappedCommands.claude-fnox.command;
        in
        pkgs.runCommand "emerald-claude-fnox-launcher" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
          script=${launcher}/bin/claude
          shellcheck "$script"
          if grep -q npm-global "$script"; then exit 1; fi
          grep -qE '^exec /nix/store/[^ ]+-claude-code-[^ ]+/bin/claude "\$@"$' "$script"

          script=${optedIn}/bin/claude
          shellcheck "$script"
          grep -qF '${home.home.homeDirectory}/.npm-global/bin/claude' "$script"
          grep -qE '^ *export PATH=/nix/store/[^ ]+-bubblewrap-[^ ]+/bin:/nix/store/[^ ]+-socat-[^ ]+/bin:"\$PATH"$' "$script"
          grep -qE '^exec /nix/store/[^ ]+-claude-code-[^ ]+/bin/claude "\$@"$' "$script"
          touch $out
        '';
      # WHY: herdr comes from the one llm-agents pin (prebuilt on
      # cache.numtide.com), not a second pin or a local source build.
      checks.emerald-herdr-llm-agents =
        let
          agents = inputs.llm-agents.packages.x86_64-linux;
          herdrCfg = home.programs.herdr;
        in
        if herdrCfg.package == agents.herdr
          && herdrCfg.desktopApp.package == agents.herdr-app
          && herdrCfg.core.package == agents.herdr-core
        then pkgs.runCommand "emerald-herdr-llm-agents" { } "touch $out"
        else throw "Emerald's herdr, herdr-app and herdr-core must come from inputs.llm-agents";
      checks.emerald-herdr-mobile =
        if lib.elem "herdr-core" actual.packages
          && lib.elem "default.target" core.Install.WantedBy
          && core.Service.Type == "oneshot"
          && lib.any (lib.hasSuffix "/bin/hc server start") core.Service.ExecStart
          && operator.linger
          && operator.shell.pname == "bash-interactive"
          && lib.elem "deepwatrcreatur" host.config.custom.fishInteractiveShell.users
          && lib.elem ../keys/herdr-mobile-1.pub operator.openssh.authorizedKeys.keyFiles
          && lib.elem ../keys/herdr-mobile-2.pub operator.openssh.authorizedKeys.keyFiles
        then pkgs.runCommand "emerald-herdr-mobile" { } "touch $out"
        else throw "Emerald Herdr mobile requires hc, its autostart unit, user linger, Bash for SSH, and both mobile public keys";
      checks.emerald-amdgpu-stability =
        let
          emerald = config.flake.nixosConfigurations.emerald.config;
          vivaldiPolicy = builtins.fromJSON emerald.environment.etc."vivaldi/policies/managed/disable-gpu.json".text;
        in
        if emerald.boot.kernelPackages.kernel.version == pkgs.linuxPackages_latest.kernel.version
          && emerald.programs.chromium.enable
          && emerald.programs.chromium.extraOpts.HardwareAccelerationModeEnabled == false
          && vivaldiPolicy.HardwareAccelerationModeEnabled == false
        then pkgs.runCommand "emerald-amdgpu-stability" { } "touch $out"
        else throw "Emerald must use linuxPackages_latest and disable GPU acceleration via Chrome and Vivaldi policies";
    };
}
