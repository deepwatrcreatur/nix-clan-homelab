# WHY: consistent backup copies of Podman containers' state for clan.core.state
# (docs/disaster-recovery.md#container-state), used by the service aspects.
{ config, lib, pkgs }:
let
  root = "/var/backup/containers";
  path = ''
    export PATH=${
      lib.makeBinPath [
        config.virtualisation.podman.package
        config.systemd.package
        pkgs.coreutils
        pkgs.rsync
      ]
    }
  '';
  # SECURITY: copies and dumps hold tokens and password hashes.
  prepare = name: ''
    ${path}
    umask 077
    mkdir -p ${root}/${name}
    chmod 0700 /var/backup ${root} ${root}/${name}
  '';
  copyName = dir: lib.replaceStrings [ "/" ] [ "-" ] (lib.removePrefix "/var/lib/" dir);
in
rec {
  /**
    Shell that copies `dirs` into the backup folder of `name` while `container`
    is paused, so databases inside them are captured at one instant.

    # Inputs

    `name`
    : Backup folder name below `/var/backup/containers`.

    `container`
    : Podman container that writes to `dirs`. A stopped container is copied as is.

    `dirs`
    : Host directories below `/var/lib`.

    `whilePaused`
    : Extra shell run during the pause, such as a `dump` of the app's database
      container, so that it matches the copied files.
  */
  copyPaused =
    {
      name,
      container,
      dirs,
      whilePaused ? "",
    }:
    ''
      staging=${root}/${name}/files
      rm -rf "$staging.new"
      mkdir -p "$staging.new"
      # WHY: pausing, unlike a restart, neither drops the app nor pulls a newer
      # image (--pull=newer in container-stack.nix).
      if [ "$(podman inspect -f '{{.State.Status}}' ${container} 2>/dev/null || true)" = running ]; then
        trap 'podman unpause ${container} >/dev/null' EXIT
        podman pause ${container} >/dev/null
      fi
      ${whilePaused}
      ${lib.concatMapStringsSep "\n" (dir: ''cp -a --reflink=auto ${dir} "$staging.new/${copyName dir}"'') dirs}
      if [ "$(podman inspect -f '{{.State.Status}}' ${container} 2>/dev/null || true)" = paused ]; then
        podman unpause ${container} >/dev/null
      fi
      trap - EXIT
      rm -rf "$staging"
      mv "$staging.new" "$staging"
    '';

  /**
    Shell that puts the copies made by `copyPaused` back into `dirs`. The
    container must be stopped.
  */
  restoreCopies =
    { name, dirs, ... }:
    lib.concatMapStringsSep "\n" (dir: ''
      mkdir -p ${dir}
      rsync -a --delete --checksum ${root}/${name}/files/${copyName dir}/ ${dir}/
    '') dirs;

  /**
    Shell that writes the output of `command`, run by `sh` inside `container`,
    to the file `dump` in the backup folder of `name`.
  */
  dump =
    {
      name,
      container,
      command,
    }:
    ''
      podman exec ${container} sh -c ${lib.escapeShellArg command} > ${root}/${name}/dump.tmp
      test -s ${root}/${name}/dump.tmp
      mv ${root}/${name}/dump.tmp ${root}/${name}/dump
    '';

  /**
    Shell that feeds the file `dump` to `command` inside `container`, once
    `ready` succeeds there.
  */
  loadDump =
    {
      name,
      container,
      command,
      ready,
    }:
    ''
      systemctl start podman-${container}.service
      for _ in $(seq 60); do
        if podman exec ${container} sh -c ${lib.escapeShellArg ready} >/dev/null 2>&1; then break; fi
        sleep 1
      done
      podman exec -i ${container} sh -c ${lib.escapeShellArg command} < ${root}/${name}/dump
    '';

  /**
    A `clan.core.state` entry.

    # Inputs

    `name`
    : Backup folder name.

    `backup`, `restore`
    : Shell from the helpers above.

    `stop`
    : Containers stopped during `restore` and started after it.

    `alsoStart`
    : Units that systemd stops along with those containers (`PartOf`, `Requires`)
      but does not start again with them.
  */
  mkState =
    {
      name,
      backup,
      restore,
      stop,
      alsoStart ? [ ],
    }:
    let
      units = lib.concatMapStringsSep " " (container: "podman-${container}.service") stop;
    in
    {
      folders = [ "${root}/${name}" ];
      preBackupScript = prepare name + backup;
      postRestoreScript = ''
        ${path}
        systemctl stop ${units}
        trap 'systemctl start ${units} ${toString alsoStart}' EXIT
        ${restore}
      '';
    };

  /**
    A `clan.core.state` entry for a container whose whole state is files.
    Takes the arguments of `copyPaused`.
  */
  mkFileState =
    args:
    mkState {
      inherit (args) name;
      backup = copyPaused args;
      restore = restoreCopies args;
      stop = [ args.container ];
    };
}
