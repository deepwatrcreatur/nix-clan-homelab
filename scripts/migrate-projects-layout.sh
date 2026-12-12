#!/usr/bin/env bash
# Move this machine's repos to the ~/Projects layout (modules/_hm/emerald-shell/project-layout.nix):
#
#   ~/flakes/<repo>                   -> ~/Projects/flakes/<repo>
#   ~/flakes-worktrees/<repo>/<wt>    -> ~/Projects/worktrees/<repo>/<wt>
#   ~/flakes-worktrees/<repo>/beads   -> ~/Projects/beads-recovery/<repo>
#   (beads-q creates its own active queue under ~/Projects/beads/<repo>)
#
# The script then runs `git worktree repair` for every linked worktree (worktrees store
# absolute paths in both directions, so a plain mv breaks them) and leaves
# ~/flakes and ~/flakes-worktrees as symlinks to the new directories.
#
# Usage: migrate-projects-layout.sh [--apply] [--force]
#   Without --apply it only prints what it would do.
#   --force  continue although processes have their cwd in the old directories.
# Env: PROJECTS_ROOT (default ~/Projects)
set -euo pipefail

apply=0
force=0
for arg in "$@"; do
  case $arg in
    --apply) apply=1 ;;
    --force) force=1 ;;
    -h | --help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

old_repos=$HOME/flakes
old_wt=$HOME/flakes-worktrees
root=${PROJECTS_ROOT:-$HOME/Projects}
new_repos=$root/flakes
new_wt=$root/worktrees
new_beads=$root/beads
recovery_beads=$root/beads-recovery

run() {
  printf '+ %s\n' "$*"
  if [ "$apply" = 1 ]; then "$@"; fi
}

if [ -L "$old_repos" ] && [ -L "$old_wt" ]; then
  echo "Already migrated: $old_repos and $old_wt are symlinks."
  exit 0
fi
if [ ! -d "$old_repos" ] || [ -L "$old_repos" ]; then
  echo "$old_repos is not a directory; nothing to migrate." >&2
  exit 1
fi
for dir in "$new_repos" "$new_wt"; do
  if [ -e "$dir" ] || [ -L "$dir" ]; then
    echo "$dir already exists; merge it by hand first." >&2
    exit 1
  fi
done

# GOTCHA: a shell, editor or agent sitting in a moved directory keeps working
# on the old inode but sees stale paths; ask before moving under it.
busy=""
if [ -d /proc/self ]; then
  for cwd in /proc/[0-9]*/cwd; do
    target=$(readlink "$cwd" 2>/dev/null) || continue
    case $target in
      "$old_repos" | "$old_repos"/* | "$old_wt" | "$old_wt"/*)
        pid=${cwd#/proc/}
        pid=${pid%/cwd}
        busy="$busy  $pid $(cat "/proc/$pid/comm" 2>/dev/null) $target"$'\n'
        ;;
    esac
  done
elif command -v lsof >/dev/null 2>&1; then
  busy=$(lsof -d cwd 2>/dev/null | awk -v a="$old_repos" -v b="$old_wt" \
    'NR > 1 && (index($NF, a) == 1 || index($NF, b) == 1) { print "  " $2 " " $1 " " $NF }')
fi
if [ -n "$busy" ]; then
  echo "Processes with their cwd in the old directories (stop them first):"
  printf '%s\n' "$busy"
  if [ "$apply" = 1 ] && [ "$force" = 0 ]; then
    echo "Refusing to move; rerun with --force to move anyway." >&2
    exit 1
  fi
fi

# Only <repo>/beads is a legacy queue, not e.g. <repo>/feature/beads.
legacy_queue() {
  local relative=${1#"$old_wt"/}
  case $relative in
    /* | */*/*) return 1 ;;
    ?*/beads) [ "$relative" != "$1" ] ;;
    *) return 1 ;;
  esac
}

# A replacement must be a distinct linked worktree of this same repo.
valid_replacement() {
  local path=$1 common=$2 old=$3 admin backlink
  [ -d "$path" ] && [ ! -L "$path" ] && [ -f "$path/.git" ] && [ ! -L "$path/.git" ] || return 1
  admin=$(git -C "$path" rev-parse --absolute-git-dir 2>/dev/null) || return 1
  admin=$(cd "$admin" && pwd -P) || return 1
  [ "${admin%/*}" = "$common/worktrees" ] || return 1
  IFS= read -r backlink <"$admin/gitdir" || return 1
  [ "$backlink" -ef "$path/.git" ] && [ ! "$path/.git" -ef "$old/.git" ]
}

# Map an old path to its ordinary location; queues are handled separately.
new_path() {
  local path=$1
  case $path in
    "$old_wt"/*) printf '%s\n' "$new_wt/${path#"$old_wt"/}" ;;
    "$old_repos"/*) printf '%s\n' "$new_repos/${path#"$old_repos"/}" ;;
    *) printf '%s\n' "$path" ;;
  esac
}

# INVARIANT: enumerate linked worktrees before moving anything, while the
# paths git recorded still resolve. Lines: <new repo dir>\t<old wt>\t<new wt>.
plan=$(mktemp)
alias_plan=""
trap 'rm -f "$plan" ${alias_plan:+"$alias_plan"}' EXIT
alias_plan=$(mktemp)
seen=" "
for repo in "$old_repos"/*/; do
  repo=${repo%/}
  if [ -L "$repo" ]; then continue; fi
  common=$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || continue
  common=$(cd "$common" && pwd -P)
  # WHY: list each repository once even if two directories share a git dir.
  case $seen in *" $common "*) continue ;; esac
  seen="$seen$common "
  first=1
  while IFS= read -r line; do
    case $line in
      "worktree "*)
        path=${line#worktree }
        # The first entry is the main worktree (or the bare repo itself).
        # GOTCHA: repair must run from it, not from $repo: $repo may be a
        # linked worktree that also sits in $old_repos (phoenix's
        # nch-darwin-bootstrap sorts before nix-clan-homelab), and the move
        # breaks a linked worktree's .git file before the repairs run.
        if [ "$first" = 1 ]; then first=0; main=$path; continue; fi
        # GOTCHA: repair matches a worktree to the repo it runs in by the
        # admin entry's name, so pointing it at another repo's worktree would
        # rewrite that worktree's .git; only plan worktrees whose .git is ours.
        if [ -f "$path/.git" ]; then
          gitdir=$(sed -n 's/^gitdir: //p' "$path/.git")
          case $(cd "$(dirname "$gitdir")" 2>/dev/null && pwd -P) in
            "$common"/worktrees) ;;
            *) echo "  skip: $path belongs to another repository"; continue ;;
          esac
        fi
        dest=$(new_path "$path")
        if legacy_queue "$path" && [ -e "$path" ]; then
          relative=${path#"$old_wt"/}
          dest=$new_beads/${relative%/beads}
          if [ -L "$new_beads" ] || { [ -e "$new_beads" ] && [ ! -d "$new_beads" ]; }; then
            echo "$new_beads is not a real directory; nothing moved." >&2
            exit 1
          fi
          if { [ -e "$dest" ] || [ -L "$dest" ]; } && ! valid_replacement "$dest" "$common" "$path"; then
            echo "$dest is not a distinct linked worktree of $repo; nothing moved." >&2
            exit 1
          fi
          # GOTCHA: beads-q hard-resets the active queue even on reads. Keep
          # the old worktree outside that path whether or not a new one exists.
          dest=$recovery_beads/${relative%/beads}
          if [ -L "$recovery_beads" ] || { [ -e "$recovery_beads" ] && [ ! -d "$recovery_beads" ]; } ||
             [ -e "$dest" ] || [ -L "$dest" ]; then
            echo "Recovery path $dest is unavailable; nothing moved." >&2
            exit 1
          fi
          printf '  keep: %s -> %s (outside the beads-q reset path)\n' "$path" "$dest"
        fi
        printf '%s\t%s\t%s\n' "$(new_path "$main")" "$path" "$dest" >>"$plan"
        ;;
    esac
  done < <(git -C "$repo" worktree list --porcelain)
done

# WHY: cross-tree aliases need retargeting after the directories move.
# Resolve them first and honor the recovery destination of any queue.
if [ -d "$old_wt" ] && [ ! -L "$old_wt" ]; then
  physical_old_wt=$(cd -P "$old_wt" && pwd -P)
  for alias in "$old_repos"/*/; do
    alias=${alias%/}
    [ -L "$alias" ] || continue
    physical_target=$(cd -P "$alias" && pwd -P) || continue
    case $physical_target in
      "$physical_old_wt") dest=$new_wt ;;
      "$physical_old_wt"/*)
        target=$old_wt/${physical_target#"$physical_old_wt"/}
        dest=$(new_path "$target")
        while IFS=$'\t' read -r _ old new; do
          case $target in
            "$old" | "$old"/*) dest=$new${target#"$old"}; break ;;
          esac
        done <"$plan"
        ;;
      *) continue ;;
    esac
    printf '%s\t%s\n' "$(new_path "$alias")" "$dest" >>"$alias_plan"
  done
fi

run mkdir -p "$root"
run mv "$old_repos" "$new_repos"
if [ -d "$old_wt" ] && [ ! -L "$old_wt" ]; then
  run mv "$old_wt" "$new_wt"
fi

while IFS=$'\t' read -r repo old new; do
  if ! legacy_queue "$old"; then continue; fi
  moved=$new_wt/${old#"$old_wt"/}
  if { [ "$apply" = 0 ] && [ -e "$old" ]; } || { [ "$apply" = 1 ] && [ -e "$moved" ]; }; then
    if [ -e "$new" ] || [ -L "$new" ]; then
      echo "Queue destination $new appeared during migration; old queue kept at $moved." >&2
      exit 1
    fi
    run mkdir -p "${new%/*}"
    run mv "$moved" "$new"
    if [ "$apply" = 1 ]; then rmdir "${moved%/*}" 2>/dev/null || true; fi
  fi
done <"$plan"

# WHY: given the new path of each worktree, `git worktree repair` run from the
# moved repo rewrites both the worktree's .git file and the repo's backlink.
while IFS=$'\t' read -r repo old new; do
  if { [ "$apply" = 0 ] && [ -e "$old" ]; } || { [ "$apply" = 1 ] && [ -e "$new" ]; }; then
    run git -C "$repo" worktree repair "$new"
  else
    echo "  skip: $old is gone (git worktree prune in $repo cleans it up)"
  fi
done <"$plan"

while IFS=$'\t' read -r alias dest; do
  if [ "$apply" = 1 ] && { [ ! -L "$alias" ] || [ ! -d "$dest" ]; }; then
    echo "Cannot retarget $alias to $dest; alias left unchanged." >&2
    exit 1
  fi
  run ln -sfn "$dest" "$alias"
done <"$alias_plan"

run ln -s "$new_repos" "$old_repos"
if [ "$apply" = 0 ] || [ ! -e "$old_wt" ]; then
  run ln -s "$new_wt" "$old_wt"
fi

if [ "$apply" = 1 ]; then
  echo
  echo "Checking worktrees:"
  for repo in "$new_repos"/*/; do
    git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || continue
    git -C "$repo" worktree list | grep -E 'prunable|missing' | sed "s|^|  ${repo%/}: |" || true
  done
fi

flake=$new_wt/nix-clan-homelab/main
if [ ! -e "$flake" ]; then
  echo
  echo "NH_FLAKE will be $flake, which does not exist. Create it with:"
  echo "  git -C $new_repos/nix-clan-homelab worktree add $flake main"
fi
if [ "$apply" = 0 ]; then
  echo
  echo "Dry run; rerun with --apply to make these changes."
fi
