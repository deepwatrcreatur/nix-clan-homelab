# Copies Borg repositories while holding their locks, so that each copy is a
# complete repository. Usage: stage-borg-repos <target> <repository>...
{
  borgbackup,
  coreutils,
  writeShellApplication,
}:
writeShellApplication {
  name = "stage-borg-repos";
  runtimeInputs = [
    borgbackup
    coreutils
  ];
  text = ''
    target="$1"
    shift
    export BORG_BASE_DIR="$target/.borg"
    for repo in "$@"; do
      copy="$target/$(basename "$repo")"
      rm -rf "$copy"
      borg with-lock --lock-wait 3600 "$repo" cp -a --reflink=auto "$repo" "$copy"
      # The copied lock would make a restored repository look busy.
      rm -rf "$copy"/lock.*
    done
  '';
}
