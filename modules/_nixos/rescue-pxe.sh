# rescue-pxe: manage the published rescue releases (docs/rescue.md).
# ROOT is set by rescue-pxe.nix.
usage() {
  cat <<'USAGE'
Usage:
  rescue-pxe install <release>   copy a `rescue-release` store path and verify it
  rescue-pxe activate <version>  verify a version and boot it from the PXE menu
  rescue-pxe deactivate          remove the rescue entries' target
  rescue-pxe list                list versions; * marks the active one
  rescue-pxe remove <version>    delete a version that is not active
USAGE
  exit 2
}

active() { readlink "$ROOT/current" 2>/dev/null || true; }

verify() { (cd "$1" && sha256sum --check --quiet SHA256SUMS); }

# Versions become path components and are typed by hand.
check_version() {
  case "$1" in
    "" | .* | *[!A-Za-z0-9._-]* | current)
      echo "rescue-pxe: invalid version '$1'" >&2
      exit 2
      ;;
  esac
}

command=${1:-}
case "$command" in
  install)
    [ $# -eq 2 ] || usage
    version=$(cat "$2/version")
    check_version "$version"
    if [ -e "$ROOT/$version" ]; then
      echo "rescue-pxe: $version is already installed" >&2
      exit 1
    fi
    # Leftovers of interrupted copies.
    rm -rf "$ROOT"/.incoming.*
    incoming=$(mktemp -d "$ROOT/.incoming.XXXXXX")
    trap 'rm -rf "$incoming"' EXIT
    cp -rL --no-preserve=mode,ownership "$2/." "$incoming/"
    verify "$incoming"
    chmod 0755 "$incoming"
    mv -T "$incoming" "$ROOT/$version"
    echo "installed $version; boot it with: rescue-pxe activate $version"
    ;;
  activate)
    [ $# -eq 2 ] || usage
    check_version "$2"
    if [ ! -d "$ROOT/$2" ]; then
      echo "rescue-pxe: $2 is not installed" >&2
      exit 1
    fi
    verify "$ROOT/$2"
    previous=$(active)
    ln -sfn "$2" "$ROOT/.current.new"
    # Rename, so that a client never finds the link missing.
    mv -T "$ROOT/.current.new" "$ROOT/current"
    echo "active: $2${previous:+ (was $previous)}"
    ;;
  deactivate)
    [ $# -eq 1 ] || usage
    rm -f "$ROOT/current"
    ;;
  list)
    [ $# -eq 1 ] || usage
    current=$(active)
    for dir in "$ROOT"/*/; do
      version=$(basename "$dir")
      [ "$version" != current ] && [ -d "$dir" ] || continue
      if [ "$version" = "$current" ]; then echo "* $version"; else echo "  $version"; fi
    done
    ;;
  remove)
    [ $# -eq 2 ] || usage
    check_version "$2"
    if [ "$(active)" = "$2" ]; then
      echo "rescue-pxe: $2 is active; activate another version first" >&2
      exit 1
    fi
    rm -rf "${ROOT:?}/$2"
    ;;
  *) usage ;;
esac
