#!/usr/bin/env bash
# Regression test for scripts/migrate-projects-layout.sh: a linked worktree
# that lives in ~/flakes beside its main repo and sorts before it. phoenix's
# nch-darwin-bootstrap did this, and `git worktree repair` ran from that
# worktree after the move broke it ("not a git repository: (null)").
set -euo pipefail
script=$1
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
HOME=$(mktemp -d)
export HOME
mkdir -p "$HOME/flakes" "$HOME/flakes-worktrees/repo"
git init -q -b main "$HOME/flakes/repo"
git -C "$HOME/flakes/repo" commit -q --allow-empty -m init
git -C "$HOME/flakes/repo" worktree add -q "$HOME/flakes/aaa-sibling" -b sibling
git -C "$HOME/flakes/repo" worktree add -q "$HOME/flakes-worktrees/repo/feat" -b feat

bash "$script" --apply

# INVARIANT: the move is complete without the compat symlinks.
rm "$HOME/flakes" "$HOME/flakes-worktrees"
for wt in Projects/flakes/aaa-sibling:sibling Projects/worktrees/repo/feat:feat Projects/flakes/repo:main; do
  dir=$HOME/${wt%%:*}
  branch=$(git -C "$dir" rev-parse --abbrev-ref HEAD)
  [ "$branch" = "${wt##*:}" ] || { echo "FAIL: $dir is on '$branch'" >&2; exit 1; }
done
if grep -rl -e "$HOME/flakes/" -e "$HOME/flakes-worktrees/" \
     "$HOME/Projects/flakes/repo/.git/worktrees" \
     "$HOME/Projects/flakes/aaa-sibling/.git" "$HOME/Projects/worktrees/repo/feat/.git"; then
  echo "FAIL: git metadata still points at the old paths" >&2
  exit 1
fi
echo "migrate-projects-layout: ok"
