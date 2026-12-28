# WHY: pyrite is Intel; an arm64-only cask fails `brew bundle` during
# darwin-rebuild switch, and the macminim4 casks and macOS defaults must
# stay declared, with GNU rsync instead of macOS's openrsync.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      darwin = config.flake.darwinConfigurations.pyrite.config;
      casks = map (c: c.name) darwin.homebrew.casks;
      amethystCasks = map (c: c.name) config.flake.darwinConfigurations.amethyst.config.homebrew.casks;
      # WHY: pyrite declares no rsync jobs yet; evaluate one so a broken
      # launchd mapping fails here instead of on the first real job.
      withJob = (config.flake.darwinConfigurations.pyrite.extendModules {
        modules = [{
          services.rsync-enhanced.jobs.sample = {
            name = "sample";
            source = "/tmp/a/";
            destination = "/tmp/b/";
            schedule = "daily";
          };
        }];
      }).config;
      sampleAgent = withJob.launchd.agents.sample.serviceConfig;
      # WHY: pyrite runs upstream Nix; nix-darwin's nix.conf validation fails
      # the switch on Determinate-only settings, and Linux CI cannot build it.
      determinateOnly = [ "max-open-files" "lazy-trees" "eval-cores" "parallel-eval" "external-builders" ];
      home = darwin.home-manager.users.${darwin.system.primaryUser};
      homeNames = map (p: p.pname or p.name) home.home.packages;
      ghFnox = lib.findFirst (p: (p.name or "") == "gh-fnox") null home.home.packages;
      beadsQ = lib.findFirst (p: (p.name or "") == "beads-q") null home.home.packages;
      brews = map (b: b.name) darwin.homebrew.brews;
      systemNames = map (p: p.pname or p.name) darwin.environment.systemPackages;
      expected = [ "betterdisplay" "cmux" "ghostty" "karabiner-elements" "visual-studio-code" "zoom" "claude-code" "codex" "iina" "megacmd-app" "neohtop" "handy" ];
    in
    {
      checks.pyrite-darwin =
        # WHY: commits made on the Mac are signed with the key GitHub knows.
        assert home.programs.git.settings.gpg.format == "ssh" && home.programs.git.settings.commit.gpgsign;
        assert home.programs.git.settings.user.signingkey == "~/.ssh/id_ed25519.pub";
        assert home.programs.git.settings.user.email == "deepwatrcreatur@gmail.com";
        assert home.programs.ssh.settings."github.com".data.IdentityFile == "~/.ssh/id_ed25519";
        assert darwin.system.defaults.CustomUserPreferences."com.apple.dock".wvous-tr-corner == 2;
        assert darwin.system.defaults.CustomSystemPreferences == { };
        assert lib.take 2 (map (a: a.tile-data.file-data._CFURLString) darwin.system.defaults.dock.persistent-apps) == [ "/System/Applications/Apps.app" "/System/Applications/Mission Control.app" ];
        assert darwin.homebrew.enable && darwin.nix-homebrew.enable;
        # WHY: modules/darwin-hosts.nix names each configuration after its host.
        assert darwin.networking.hostName == "pyrite";
        assert darwin.networking.computerName == "pyrite";
        # WHY: emerald's cache adds to cache.nixos.org rather than replacing it,
        # and the push config names a token file instead of carrying a token.
        assert lib.elem "https://cache.nixos.org/" darwin.nix.settings.substituters;
        assert lib.elem "http://attic-cache:5001/cache-local" darwin.nix.settings.substituters;
        assert lib.length (lib.filter (u: u == "https://cache.nixos.org/") darwin.nix.settings.substituters) == 1;
        assert lib.elem "cache-local:pTXNNDRUFiGxQZmx7SAN4Pl82mDrZcbVq7H5nyFXfM8=" darwin.nix.settings.trusted-public-keys;
        # WHY: watch-store misses new store paths on macOS, and only root may
        # reach the LAN cache from a Nix-built binary (Local Network privacy).
        assert lib.hasInfix "attic-post-build-push" darwin.nix.settings.post-build-hook;
        assert !(darwin.launchd.daemons ? attic-watch-store) && !(home.launchd.agents ? attic-watch-store);
        assert lib.hasInfix "token-file" home.xdg.configFile."attic/config.toml".text;
        assert lib.all (c: lib.elem c casks) expected;
        assert lib.elem "handy" amethystCasks;
        assert !(lib.elem "raycast" casks);
        assert darwin.system.defaults.dock.orientation == "left";
        assert darwin.system.defaults.finder.ShowPathbar;
        assert darwin.system.defaults.NSGlobalDomain.KeyRepeat == 2;
        # WHY: OLED burn-in protection and avoiding macOS 26's leaky
        # Flurry/NeptuneOneWallpaper extensions.
        assert darwin.system.defaults.CustomUserPreferences."com.apple.screensaver".showClock == 0;
        assert lib.hasInfix "configure-oled-safe-wallpaper" home.home.activation.oledSafeWallpaper.data;
        # WHY: macminim4's tools, each from a source with current Intel builds.
        # WHY: these moved to casks (current Intel builds); Nix must not install them too.
        assert !(lib.any (n: lib.elem n homeNames) [ "megacmd" "neohtop" ]);
        assert lib.all (n: lib.elem n homeNames) [ "rtk" "gemini-cli" "amp" "forgecode" "kilocode-cli" "workmux" "herdr" "hunkdiff" "gh-fnox" "cmake" ];
        # WHY: fnox's own gh-fnox ships no bin/gh, so ssh and Heeler found no gh;
        # the repo's gh-fnox links it, and fnox's copy would clash on bin/gh-fnox.
        assert ghFnox != null && ghFnox.meta.mainProgram == "gh" && lib.hasInfix "/bin/gh\"" ghFnox.buildCommand;
        assert !(home.programs.fnox.wrappedCommands ? gh-fnox);
        # WHY: the shared Intel Mac home enables the HTPC apps (docs/htpc.md).
        assert home.programs.youtube-tv.enable && lib.elem "youtube-tv-app" homeNames;
        assert home.programs.plex-htpc.enable && lib.elem "plex-htpc" casks;
        assert home.programs.htpc-switch.enable && lib.elem "hammerspoon" casks;
        assert lib.hasInfix "karabiner-merge-rule" home.home.activation.htpcSwitchKarabiner.data;
        assert lib.hasInfix "hs.hotkey.bind" home.xdg.configFile."hammerspoon/init.lua".text;
        assert home.launchd.agents.hammerspoon.enable;
        assert lib.drop 4 (map (a: a.tile-data.file-data._CFURLString) darwin.system.defaults.dock.persistent-apps) == [ "/Applications/Plex HTPC.app" "/Users/deepwatrcreatur/Applications/Home Manager Apps/YouTube TV.app" ];
        # WHY: herdr-app/herdr-core come from llm-agents' overlay on Intel, and
        # herdr-core's autostart is a systemd unit Home Manager rejects on macOS.
        assert lib.elem "herdr-app" homeNames && lib.elem "herdr-core" homeNames;
        assert !(home.systemd.user.services ? herdr-core);
        # WHY: macOS has no flock(1); beads-q must carry its own or every call fails.
        assert beadsQ != null && lib.hasInfix "flock" beadsQ.text && lib.elem "beads-rust" homeNames;
        assert home.home.sessionVariables.NH_FLAKE == "/Users/deepwatrcreatur/Projects/worktrees/nix-clan-homelab/main";
        assert lib.all (b: lib.elem b brews) [ "mole" "ccat" ];
        # WHY: Homebrew source builds (ripgrep, python) fail on Intel here.
        assert !(lib.elem "anomalyco/tap/opencode-v2" brews) && lib.elem "opencode" homeNames;
        assert lib.versionAtLeast darwin.nix.package.version "2.35";
        assert !(lib.elem "bitwarden-cli" brews) && lib.elem "bitwarden-cli" homeNames;
        # WHY: Homebrew 6 aborts the switch on formulae from untrusted taps.
        assert lib.all (t: t.trusted) darwin.homebrew.taps;
        assert !(lib.elem "mactop" brews);
        assert lib.hasInfix "@tobilu/qmd@"
          darwin.home-manager.users.${darwin.system.primaryUser}.home.activation.npmGlobalPackages.data;
        assert !(lib.any (k: lib.elem k determinateOnly) (lib.attrNames darwin.nix.settings));
        assert lib.elem "rsync" systemNames && lib.elem "lazyrsync" systemNames;
        # WHY: every Intel hackintosh (pyrite, amethyst) samples Mach port counts
        # and captures lsmp snapshots when WindowServer crosses leak thresholds
        # (docs/darwin-mach-ports.md).
        assert lib.elem "mach-ports-report" systemNames;
        assert darwin.launchd.daemons ? mach-port-monitor
          && darwin.launchd.daemons.mach-port-monitor.serviceConfig.StartInterval == 300
          && darwin.launchd.daemons.mach-port-monitor.serviceConfig.StandardErrorPath == "/var/log/mach-port-monitor.err"
          && lib.head darwin.launchd.daemons.mach-port-monitor.serviceConfig.ProgramArguments == "/bin/sh";
        assert lib.any (p: (p.pname or p.name) == "mach-ports-report")
          config.flake.darwinConfigurations.amethyst.config.environment.systemPackages;
        assert config.flake.darwinConfigurations.amethyst.config.launchd.daemons ? mach-port-monitor;
        assert (lib.head sampleAgent.StartCalendarInterval).Hour == 2;
        assert lib.hasPrefix "/Users/" sampleAgent.StandardOutPath;
        assert lib.hasInfix "AutomaticallyInstallMacOSUpdates -bool false"
          darwin.system.activationScripts.postActivation.text;
        # WHY: nix-darwin's /etc/resolver/ts.net symlink points into /nix/store
        # via /etc/static, which tailscaled's os.OpenRoot rejects on macOS
        # (nch-sny.126); tailscaled writes its own regular resolver file.
        assert darwin.services.tailscale.enable;
        assert !(darwin.environment.etc."resolver/ts.net".enable);
        assert !(lib.hasInfix "resolver/ts.net" darwin.system.build.etc.buildCommand);
        assert !(config.flake.darwinConfigurations.amethyst.config.environment.etc."resolver/ts.net".enable or false);
        # WHY: pyrite is a clan darwin machine (nch-sny.74): its vars decrypt with
        # the uploaded machine key, and fnox seeds from the user-owned files.
        assert config.flake.clan.inventory.machines.pyrite.machineClass == "darwin";
        assert darwin.sops.age.keyFile == "/var/lib/sops-nix/key.txt";
        assert darwin.sops.secrets."vars/workstation-user-secrets/github-token".owner == "deepwatrcreatur";
        assert home.programs.fnox.seedSecretSources.GITHUB_TOKEN
          == [ "/run/secrets/vars/workstation-user-secrets/github-token" ];
        assert home.programs.fnox.configRelativePath == "fnox/clan-defaults.toml";
        # WHY: fnox seeds during Home Manager's activation; the secrets must be
        # installed before it, or a first switch seeds nothing.
        assert lib.hasInfix "Setting up secrets" (
          lib.head (lib.splitString "home-manager" darwin.system.activationScripts.postActivation.text)
        );
        pkgs.runCommand "pyrite-darwin" { } "touch $out";
    };
}
