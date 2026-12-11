#!/usr/bin/env bash
# Exercise the public migration entry point against disposable Git worktrees.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/migrate-projects-layout.sh
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset PROJECTS_ROOT BEADS_Q_DIR BEADS_Q_ROOT BEADS_Q_REMOTE BEADS_Q_BRANCH

setup() {
  export HOME="$fixture/$1"
  repo=$HOME/flakes/example
  legacy=$HOME/flakes-worktrees/example/beads
  active=$HOME/Projects/beads/example
  recovery=$HOME/Projects/beads-recovery/example
  mkdir -p "$repo"
  git -C "$repo" init -q
  git -C "$repo" -c user.name=Test -c user.email=test@example.invalid commit -qm initial --allow-empty
  git -C "$repo" worktree add -q --detach "$legacy"
}

check_worktree() {
  test "$(git -C "$1" rev-parse --show-toplevel)" = "$1"
  git -C "$HOME/Projects/flakes/example" worktree list --porcelain |
    grep -Fx "worktree $1" >/dev/null
}

setup normal
nested=$HOME/flakes-worktrees/example/feature/beads
git -C "$repo" worktree add -q --detach "$nested"
ln -s ../flakes-worktrees/example/feature/beads "$HOME/flakes/cross-tree"
ln -s ../flakes-worktrees/example/beads "$HOME/flakes/legacy-alias"
ln -s example "$HOME/flakes/same-tree"
bash "$script" --apply >"$fixture/normal.log"
check_worktree "$recovery"
check_worktree "$HOME/Projects/worktrees/example/feature/beads"
test "$HOME/Projects/flakes/cross-tree" -ef "$HOME/Projects/worktrees/example/feature/beads"
test "$HOME/Projects/flakes/legacy-alias" -ef "$recovery"
test "$(readlink "$HOME/Projects/flakes/same-tree")" = "example"
test ! -e "$active"

setup unpublished
git -C "$repo" worktree add -q --detach "$active"
git -C "$legacy" -c user.name=Test -c user.email=test@example.invalid commit -qm unpublished --allow-empty
unpublished=$(git -C "$legacy" rev-parse HEAD)
active_head=$(git -C "$active" rev-parse HEAD)
test "$unpublished" != "$active_head"
test -z "$(git -C "$legacy" status --porcelain)"
bash "$script" >"$fixture/dry-run.log"
grep -F "$recovery" "$fixture/dry-run.log" >/dev/null
test -d "$legacy"
test ! -e "$recovery"
test ! -e "$HOME/Projects/flakes"
bash "$script" --apply >"$fixture/unpublished.log"
check_worktree "$active"
check_worktree "$recovery"
test "$(git -C "$recovery" rev-parse HEAD)" = "$unpublished"
test "$(git -C "$active" rev-parse HEAD)" = "$active_head"
bash "$script" --apply >"$fixture/rerun.log"
test "$(git -C "$recovery" rev-parse HEAD)" = "$unpublished"

setup dirty
git -C "$repo" worktree add -q --detach "$active"
printf 'local work\n' >"$legacy/local.txt"
bash "$script" --apply >"$fixture/dirty.log"
check_worktree "$recovery"
test "$(cat "$recovery/local.txt")" = "local work"

setup equivalent
git -C "$repo" worktree add -q --detach "$active"
bash "$script" --apply >"$fixture/equivalent.log"
check_worktree "$recovery"
test "$(git -C "$recovery" rev-parse HEAD)" = "$(git -C "$active" rev-parse HEAD)"

setup blocked
git -C "$repo" worktree add -q --detach "$active"
mkdir -p "$recovery"
printf 'keep me\n' >"$recovery/sentinel"
if bash "$script" --apply >"$fixture/blocked.log" 2>&1; then
  echo "expected migration to reject an occupied recovery path" >&2
  exit 1
fi
grep -F 'nothing moved' "$fixture/blocked.log" >/dev/null
test "$(cat "$recovery/sentinel")" = "keep me"
test -d "$legacy"
test ! -e "$HOME/Projects/flakes"
test ! -e "$HOME/Projects/worktrees"

setup wrong_repo
mkdir -p "$active"
git -C "$active" init -q
if bash "$script" --apply >"$fixture/wrong-repo.log" 2>&1; then
  echo "expected migration to reject an unrelated replacement" >&2
  exit 1
fi
grep -F 'nothing moved' "$fixture/wrong-repo.log" >/dev/null
test -d "$legacy"
test -d "$active/.git"
test ! -e "$HOME/Projects/flakes"

setup bare
# The live layout also uses bare control repos and detached checkout worktrees.
rm -rf "$repo" "$legacy"
git init -q --bare "$repo"
seed="$HOME/seed"
git init -q "$seed"
git -C "$seed" -c user.name=Test -c user.email=test@example.invalid commit -qm initial --allow-empty
git -C "$seed" push -q "$repo" HEAD:refs/heads/test
git -C "$repo" worktree add -q --detach "$legacy" refs/heads/test
git -C "$repo" worktree add -q --detach "$active" refs/heads/test
bash "$script" --apply >"$fixture/bare.log"
check_worktree "$active"
check_worktree "$recovery"


# With no replacement, the first real beads-q read must not reset the legacy
# worktree. Use a local remote and stub only the beads-rust executable.
setup first_read
mkdir -p "$legacy/.beads" "$fixture/bin"
cat >"$fixture/bin/beads-rust" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "sync --import-only" | "ready --json") exit 0 ;;
  *) exit 99 ;;
esac
EOF
chmod +x "$fixture/bin/beads-rust"
git init -q --bare "$fixture/remote"
printf 'published\n' >"$legacy/.beads/issues.jsonl"
git -C "$legacy" add .beads/issues.jsonl
git -C "$legacy" -c user.name=Test -c user.email=test@example.invalid commit -qm published
published=$(git -C "$legacy" rev-parse HEAD)
git -C "$repo" remote add origin "$fixture/remote"
git -C "$legacy" push -q origin HEAD:refs/heads/beads-queue
printf 'unpublished\n' >"$legacy/.beads/issues.jsonl"
git -C "$legacy" -c user.name=Test -c user.email=test@example.invalid commit -qam unpublished
unpublished=$(git -C "$legacy" rev-parse HEAD)
printf 'tracked local edit\n' >"$legacy/.beads/issues.jsonl"
bash "$script" --apply >"$fixture/first-read.log"
test ! -e "$active"
check_worktree "$recovery"
PATH="$fixture/bin:$PATH" bash "$(dirname "$script")/beads-queue.sh" \
  -C "$HOME/Projects/flakes/example" ready --json
check_worktree "$active"
test "$(git -C "$active" rev-parse HEAD)" = "$published"
test "$(cat "$active/.beads/issues.jsonl")" = "published"
test "$(git -C "$recovery" rev-parse HEAD)" = "$unpublished"
test "$(cat "$recovery/.beads/issues.jsonl")" = "tracked local edit"

echo "Projects migration queue regressions passed"
