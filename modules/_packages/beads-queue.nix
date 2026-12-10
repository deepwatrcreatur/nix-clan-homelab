# beads-q: runs beads-rust against the repo's shared beads-queue branch.
# UPSTREAM: the script started as unified's pkgs/beads-queue.sh. unified is
# archived, so this copy is the maintained one; it has since diverged (queue
# worktrees default to ~/Projects/beads/<repo>).
{
  beads-rust,
  coreutils,
  git,
  script,
  util-linux,
  writeShellApplication,
}:
writeShellApplication {
  name = "beads-q";
  runtimeInputs = [
    beads-rust
    coreutils
    git
    util-linux
  ];
  text = builtins.readFile script;
}
