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
      systemNames = map (p: p.pname or p.name) darwin.environment.systemPackages;
      expected = [ "cmux" "ghostty" "karabiner-elements" "visual-studio-code" "zoom" ];
    in
    {
      checks.pyrite-darwin =
        assert darwin.homebrew.enable && darwin.nix-homebrew.enable;
        assert lib.all (c: lib.elem c casks) expected;
        assert !(lib.elem "raycast" casks);
        assert darwin.system.defaults.dock.orientation == "left";
        assert darwin.system.defaults.finder.ShowPathbar;
        assert darwin.system.defaults.NSGlobalDomain.KeyRepeat == 2;
        assert !(lib.any (k: lib.elem k determinateOnly) (lib.attrNames darwin.nix.settings));
        assert lib.elem "rsync" systemNames && lib.elem "lazyrsync" systemNames;
        assert (lib.head sampleAgent.StartCalendarInterval).Hour == 2;
        assert lib.hasPrefix "/Users/" sampleAgent.StandardOutPath;
        assert lib.hasInfix "AutomaticallyInstallMacOSUpdates -bool false"
          darwin.system.activationScripts.postActivation.text;
        pkgs.runCommand "pyrite-darwin" { } "touch $out";
    };
}
