# Where repos, worktrees and beads-q queues live in the user's home.
# WHY: one option instead of paths spelled out in each module, so the layout
# can move again with a one-line change. Modules that need a path import this
# file (the module system loads it once) and read config.projectLayout.*;
# scripts read the exported variables and fall back to the same defaults.
#
#   ~/Projects/flakes/<repo>              bare repos and clones (FLAKES_DIR)
#   ~/Projects/worktrees/<repo>/<branch>  working branches (WORKTREES_DIR)
#   ~/Projects/beads/<repo>               beads-q queue worktrees (BEADS_Q_ROOT);
#                                         beads-q hard-resets them, never edit
#
# Moving an existing machine: scripts/migrate-projects-layout.sh.
{ config, lib, ... }:
let
  cfg = config.projectLayout;
in
{
  options.projectLayout = {
    root = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/Projects";
      description = "Parent directory of the repo, worktree and beads directories.";
    };
    reposDir = lib.mkOption {
      type = lib.types.str;
      default = "${cfg.root}/flakes";
      description = "Bare repos and clones, one per repo.";
    };
    worktreesDir = lib.mkOption {
      type = lib.types.str;
      default = "${cfg.root}/worktrees";
      description = "Linked worktrees, as <repo>/<branch>.";
    };
    beadsDir = lib.mkOption {
      type = lib.types.str;
      default = "${cfg.root}/beads";
      description = "beads-q queue worktrees, one per repo.";
    };
    homelabFlake = lib.mkOption {
      type = lib.types.str;
      default = "${cfg.worktreesDir}/nix-clan-homelab/main";
      description = "Checkout of nix-clan-homelab that nh, cdflake, motd and just use (NH_FLAKE).";
    };
  };

  config.home.sessionVariables = {
    FLAKES_DIR = cfg.reposDir;
    WORKTREES_DIR = cfg.worktreesDir;
    BEADS_Q_ROOT = cfg.beadsDir;
    NH_FLAKE = cfg.homelabFlake;
  };
}
