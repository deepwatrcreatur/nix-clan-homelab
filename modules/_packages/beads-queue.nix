# beads-q: runs beads-rust against the repo's shared beads-queue branch.
# UPSTREAM: the script started as unified's pkgs/beads-queue.sh. unified is
# archived, so this copy is the maintained one; it has since diverged (queue
# worktrees default to ~/Projects/beads/<repo>).
{
  beads-rust,
  coreutils,
  flock,
  git,
  lib,
  script,
  stdenv,
  util-linux,
  writeShellApplication,
}:
writeShellApplication {
  name = "beads-q";
  runtimeInputs = [
    beads-rust
    coreutils
    git
  ]
  # WHY: macOS has no flock(1); the standalone flock takes the same
  # `flock <fd>` form the script uses.
  ++ lib.optional stdenv.hostPlatform.isLinux util-linux
  ++ lib.optional stdenv.hostPlatform.isDarwin flock;
  text = builtins.readFile script;
}
