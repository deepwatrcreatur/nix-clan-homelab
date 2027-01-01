{
  description = "Homelab NixOS fleet on Clan, composed from den aspects";

  inputs = {
    # WHY: track clan's release branch; nixpkgs follows clan's pin so clan's
    # modules and CLI are tested against the same package set.
    clan-core.url = "git+https://git.clan.lol/clan/clan-core?ref=26.05";
    nixpkgs.follows = "clan-core/nixpkgs";

    # WHY: 26.05 is the final Nixpkgs release for Intel macOS.
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";

    # WHY: self-hosted Nix CI on emerald (ADR 0002, nch-ktp). Pinned: a bad bump
    # would take down the CI that has to test it.
    buildbot-nix = {
      url = "github:nix-community/buildbot-nix/12bdcf45ae7d0366dda54bf3eed6378edf8d919a";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: pinned so that the weekly lock update cannot change the routers; bump
    # it in its own PR.
    nix-router-optimized = {
      url = "github:deepwatrcreatur/nix-router-optimized/337d4e978420b2c5cc6866369881672045e1755c";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: roundtable-mcp, the multi-agent roundtable MCP server for the
    # workstations' coding agents (_hm/workstation-developer/roundtable-mcp.nix).
    agent-roundtable = {
      url = "github:deepwatrcreatur/agent-roundtable";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    # WHY: composable multi-agent fleet CLI (afo-run, afo-board, afo-exec-block,
    # afo-wasm-worker, afo-beam-worker, afo-dst) and shared agent skill for all
    # four coding workstations (_hm/workstation-developer/agent-fleet-ops.nix, nch-qmj8).
    agent-fleet-ops = {
      url = "github:deepwatrcreatur/agent-fleet-ops";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: Native Authentik identity provider module for authentik-host (nch-sny.17).
    nix-authentik = {
      url = "github:deepwatrcreatur/nix-authentik";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: Semaphore Ansible UI module for homeserver (nch-sny.16).
    nix-semaphore = {
      url = "github:deepwatrcreatur/nix-semaphore";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: Declarative NixOS service runtime via OpenTofu providers for homeserver (nch-sny.16).
    declarative-runtime = {
      url = "github:applicative-systems/declarative-runtime";
    };

    # Phoenix's existing desktop style and phone mirroring modules are
    # retained for the build-only candidate until those modules are ported.
    nix-whitesur-config = {
      url = "github:deepwatrcreatur/nix-whitesur-config";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: keep Phoenix's package set aligned with the Unified revision used
    # by its reviewed system inventory until the Phoenix migration is complete.
    nixbit = {
      url = "github:pbek/nixbit/19836d5382381190fbd1ea3190fb74e30f332782";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-iodyne = {
      url = "github:deepwatrcreatur/nix-iodyne";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    nix-lazyrsync = {
      url = "github:deepwatrcreatur/nix-lazyrsync";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-lightpanda = {
      url = "github:deepwatrcreatur/nix-lightpanda";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-omarchy-screen-mirroring = {
      url = "github:deepwatrcreatur/nix-omarchy-screen-mirroring";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    nix-omarchy-iphone-mirror = {
      url = "github:deepwatrcreatur/nix-omarchy-iphone-mirror";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    den.url = "github:denful/den/latest";
    import-tree.url = "github:vic/import-tree";

    # nch-sny.5: magic rollback for deploys that cut off their own access.
    deploy-rs.url = "github:serokell/deploy-rs";
    deploy-rs.inputs.nixpkgs.follows = "nixpkgs";

    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-snapd = {
      url = "github:nix-community/nix-snapd";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-linuxbrew = {
      url = "github:deepwatrcreatur/nix-linuxbrew/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nightscout-tui = {
      url = "github:deepwatrcreatur/nightscout-tui";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    # WHY: pinned: third-party module on every workstation, still at the revision
    # of Phoenix's migration; try a newer one there before bumping.
    openlogi = {
      url = "github:AprilNEA/OpenLogi/9ca7ef0cbd1f4577ffdc338f8288f8c3a410f013?dir=packaging";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flake-utils.url = "github:numtide/flake-utils";

    strata = {
      url = "github:deepwatrcreatur/nix-strata-filemanager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    tesla-inference-flake = {
      url = "github:deepwatrcreatur/tesla-inference-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-strata = {
      url = "github:deepwatrcreatur/nix-strata-inference";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    dmux-flake = {
      url = "github:deepwatrcreatur/nix-dmux";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    fnox = {
      url = "github:deepwatrcreatur/fnox-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: only the Intel Macs build herdr from this flake
    # (intel-workstation-home.nix); Linux takes llm-agents' prebuilt copy.
    herdr.url = "github:herdrdev/herdr/v0.9.5";

    hunk = {
      url = "github:modem-dev/hunk";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: hunk evaluates only the systems in its `systems` input, and
    # x86_64-darwin needs a Nixpkgs that still supports it (pyrite).
    hunk-darwin = {
      url = "github:modem-dev/hunk";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
      inputs.systems.follows = "systems-x86_64-darwin";
    };
    systems-x86_64-darwin.url = "github:nix-systems/x86_64-darwin";

    jj-starship = {
      url = "github:dmmulroy/jj-starship/v0.7.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    leaf = {
      # WHY: Leaf 0.20.2 requires a newer Rust toolchain than Clan's Nixpkgs pin (nch-sny.64).
      url = "github:DeepanshuMishraa/leaf/493b73884ad72851c74417a9ca84fadb2b6aa683";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: one pin for every agent tool, herdr included, so hosts carry one
    # unstable nixpkgs (the one it locks) and hit cache.numtide.com.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # WHY: Clan's 26.05 nixpkgs lacks rom. Pilot the released CLI on Linux
    # workstations until the package is available in the shared package set.
    rom = {
      url = "github:manic-systems/rom/v0.6.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-cmux-tui = {
      url = "github:deepwatrcreatur/nix-cmux-tui";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-deepseek-harness = {
      url = "github:deepwatrcreatur/nix-deepseek-harness";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-frankenterm = {
      url = "github:deepwatrcreatur/nix-frankenterm";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: the standalone Proxmox root profile imports these Home Manager modules.
    nix-attic-infra = {
      url = "github:deepwatrcreatur/nix-attic-infra";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-markit = {
      url = "github:deepwatrcreatur/nix-markit";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # WHY: no nix-rtk input anymore. llm-agents provides the rtk package
    # and its single-file HM hook module is inlined at
    # modules/_hm/workstation-developer/rtk-hooks.nix; the published
    # nix-rtk flake is retired/deprecated.

    plasma-manager = {
      url = "github:pjones/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    qmd = {
      url = "github:tobi/qmd";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    # WHY: Superlogical's official prebuilt Rex flake (nixosModules.default and
    # homeManagerModules.default); the channel URL redirects to an immutable
    # release tarball recorded in flake.lock.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # WHY: Anomaly's Hex local voice dictation for Linux desktops, through
    # upstream's own Home Manager module (decision 0003).
    # GOTCHA: no nixpkgs follows: Hex's crates need rustc 1.97 and 26.05 ships
    # 1.95, so it builds against its own nixos-unstable pin.
    hex = {
      url = "github:anomalyco/hex";
      inputs.home-manager.follows = "home-manager";
    };

    # WHY: unofficial native Linux client for Rex, which has no official Linux
    # app yet. Follows a release tag; upstream's master runs ahead of it.
    # GOTCHA: no nixpkgs follows: upstream needs a newer Rust than 26.05 ships.
    rex-rune.url = "github:shuv1337/rex-rune/v0.24.0";

    zellij-vivid-rounded = {
      url = "github:deepwatrcreatur/nix-zellij-vivid-rounded";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];
      # Every .nix file under modules/ is a flake-parts module (dendritic
      # layout). GOTCHA: import-tree skips paths with a component starting "_".
      imports = [ (inputs.import-tree ./modules) ];
    };
}
