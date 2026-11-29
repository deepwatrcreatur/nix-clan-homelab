# Multi-disk EFI System Partition (ESP) bootloader redundancy.
# WHY: mirrored disks still fail to boot if only the primary disk's ESP is
# updated during NixOS switches. Borrowed from RGBCube/ncc
# modules/linux-boot-redundancy.mod.nix; activates only when disko declares
# two or more EF00 partitions so single-disk and BIOS hosts stay untouched.
# docs/disk-layout.md#multi-disk-esp-redundancy
{
  den,
  inputs,
  lib,
  ...
}:
let
  mkInstallRedundantBoot =
    {
      pkgs,
      efiMount,
      primaryLabel,
      secondaryEsps,
      baseInstaller,
      canTouchEfiVariables,
      efiArch,
      utilLinux ? pkgs.util-linux,
      efibootmgr ? pkgs.efibootmgr,
    }:
    let
      secondaryLines = lib.concatMapStringsSep "\n" (
        entry:
        "sync_secondary ${lib.escapeShellArg entry.device} \"$mirror_root/\"${lib.escapeShellArg entry.mirrorName} ${lib.escapeShellArg entry.label}"
      ) secondaryEsps;

      mirrorLabelsBash = lib.concatMapStringsSep " " (
        entry: lib.escapeShellArg entry.label
      ) secondaryEsps;
    in
    pkgs.writeShellApplication {
      name = "install-redundant-boot";
      runtimeInputs = [
        pkgs.coreutils
        efibootmgr
        pkgs.gawk
        pkgs.rclone
        utilLinux
      ];
      text = ''
        toplevel="$1"
        primary_mount=${lib.escapeShellArg efiMount}
        mirror_root="''${ESP_MIRROR_ROOT:-/run}"
        mounted_targets=()

        cleanup() {
          local i target
          for ((i = ''${#mounted_targets[@]} - 1; i >= 0; i--)); do
            target="''${mounted_targets[i]}"
            sync --file-system "$target" || true
            umount "$target" || true
          done
        }
        trap cleanup EXIT

        # 1. Install the primary bootloader normally.
        # INVARIANT: interpolate baseInstaller directly (not toString) so Nix
        # retains its store path context in the closure.
        "${baseInstaller}" "$toplevel"

        # 2. Mirror primary ESP contents to each secondary EF00 partition.
        sync_secondary() {
          local source_dev="$1"
          local dest_dir="$2"
          local label="$3"

          mount --mkdir --options fmask=0077,dmask=0077 "$source_dev" "$dest_dir"
          mounted_targets+=("$dest_dir")

          # FAT stores timestamps at 2-second granularity.
          rclone sync --modify-window 2s "$primary_mount" "$dest_dir"
          sync --file-system "$dest_dir"
          umount "$dest_dir"
          unset 'mounted_targets[''${#mounted_targets[@]}-1]'

          ${lib.optionalString canTouchEfiVariables ''
            local existing_slots slot parent_disk part_num
            existing_slots="$(efibootmgr | awk -v lbl="$label" '
              /^Boot[0-9A-Fa-f]{4}/ {
                line = $0
                sub(/^Boot/, "", line)
                slot = substr(line, 1, 4)
                sub(/^[0-9A-Fa-f]{4}\*? /, "", line)
                sub(/\t.*$/, "", line)
                if (line == lbl) print slot
              }
            ')"
            for slot in $existing_slots; do
              efibootmgr --bootnum "$slot" --delete-bootnum >/dev/null
            done

            parent_disk="$(lsblk --noheadings --output PKNAME "$source_dev" | tr -d '[:space:]')"
            part_num="$(lsblk --noheadings --output PARTN "$source_dev" | tr -d '[:space:]')"
            efibootmgr \
              --create \
              --disk "/dev/$parent_disk" \
              --part "$part_num" \
              --label "$label" \
              --loader '\EFI\BOOT\BOOT${efiArch}.EFI' >/dev/null
          ''}
        }

        ${secondaryLines}

        ${lib.optionalString canTouchEfiVariables ''
          # 3. Put primary and mirror entries first in BootOrder while
          # preserving any remaining firmware entries.
          boot_dump="$(efibootmgr)"
          find_slot() {
            printf '%s\n' "$boot_dump" | awk -v lbl="$1" '
              /^Boot[0-9A-Fa-f]{4}/ {
                line = $0
                sub(/^Boot/, "", line)
                slot = substr(line, 1, 4)
                sub(/^[0-9A-Fa-f]{4}\*? /, "", line)
                sub(/\t.*$/, "", line)
                if (line == lbl) { print slot; exit }
              }
            '
          }

          ordered_slots=()
          primary_slot="$(find_slot ${lib.escapeShellArg primaryLabel})"
          if [ -n "$primary_slot" ]; then
            ordered_slots+=("$primary_slot")
          fi
          mirror_labels=( ${mirrorLabelsBash} )
          for lbl in "''${mirror_labels[@]}"; do
            mirror_slot="$(find_slot "$lbl")"
            if [ -n "$mirror_slot" ]; then
              ordered_slots+=("$mirror_slot")
            fi
          done

          if [ "''${#ordered_slots[@]}" -gt 0 ]; then
            current_order="$(printf '%s\n' "$boot_dump" | awk '/^BootOrder:/ { print $2; exit }')"
            IFS=',' read -r -a existing_order <<< "$current_order"
            for slot in "''${existing_order[@]}"; do
              [ -z "$slot" ] && continue
              seen=0
              for kept in "''${ordered_slots[@]}"; do
                if [ "$kept" = "$slot" ]; then
                  seen=1
                  break
                fi
              done
              if [ "$seen" -eq 0 ]; then
                ordered_slots+=("$slot")
              fi
            done

            joined_order="$(IFS=','; printf '%s' "''${ordered_slots[*]}")"
            efibootmgr --bootorder "$joined_order" >/dev/null
          fi
        ''}
      '';
    };

  espBootRedundancyModule =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      disks = config.disko.devices.disk or { };

      # Collect every GPT EF00 partition across disko disks in deterministic
      # disk-name / partition-name order.
      espPartitions = lib.concatLists (
        lib.mapAttrsToList (
          diskName: disk:
          if (disk.content.type or null) == "gpt" then
            lib.concatLists (
              lib.mapAttrsToList (
                partName: part:
                lib.optional (lib.toUpper (part.type or "") == "EF00") {
                  inherit diskName partName;
                  device = part.device;
                  mountpoint = part.content.mountpoint or null;
                }
              ) (disk.content.partitions or { })
            )
          else
            [ ]
        ) disks
      );

      efiMount = config.boot.loader.efi.efiSysMountPoint;
      mountedMatch = lib.findFirst (p: p.mountpoint == efiMount) null espPartitions;
      primaryEsp =
        if espPartitions == [ ] then
          null
        else if mountedMatch != null then
          mountedMatch
        else
          builtins.head espPartitions;

      secondaryEsps =
        if primaryEsp == null then
          [ ]
        else
          lib.imap1 (
            index: part:
            part
            // {
              mirrorName = "esp-mirror-${toString index}";
              label = "Linux Boot Manager Mirror (${part.diskName}-${part.partName})";
            }
          ) (builtins.filter (p: p.device != primaryEsp.device) espPartitions);

      primaryLabel =
        if config.boot.loader.grub.enable then "NixOS" else "Linux Boot Manager";

      # Locate the underlying NixOS bootloader installer without recursing
      # into this module's mkForce override.
      unwrapOverride =
        v: if builtins.isAttrs v && (v._type or null) == "override" then unwrapOverride v.content else v;

      baseInstaller =
        let
          otherDefs = builtins.filter (
            { file, value }:
            value ? installBootLoader && !(lib.hasInfix "esp-boot-redundancy.nix" file)
          ) options.system.build.definitionsWithLocations;
        in
        unwrapOverride (builtins.head otherDefs).value.installBootLoader;

      installRedundantBoot = mkInstallRedundantBoot {
        inherit
          pkgs
          efiMount
          primaryLabel
          secondaryEsps
          baseInstaller
          ;
        canTouchEfiVariables = config.boot.loader.efi.canTouchEfiVariables;
        efiArch = lib.toUpper pkgs.stdenv.hostPlatform.efiArch;
      };
    in
    {
      _file = ./esp-boot-redundancy.nix;
      config = lib.mkIf (secondaryEsps != [ ]) {
        system.build.installBootLoader = lib.mkForce (lib.getExe installRedundantBoot);
      };
    };
in
{
  den.aspects.esp-boot-redundancy.nixos = espBootRedundancyModule;

  perSystem =
    { pkgs, system, ... }:
    let
      diskoModule = inputs.clan-core.inputs.disko.nixosModules.disko;

      evalHost =
        extraModules:
        (inputs.nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            diskoModule
            espBootRedundancyModule
            {
              system.stateVersion = "26.05";
              boot.loader.grub = {
                enable = true;
                efiSupport = true;
                efiInstallAsRemovable = true;
                device = "nodev";
              };
              boot.loader.efi = {
                efiSysMountPoint = "/boot/efi";
                canTouchEfiVariables = true;
              };
            }
          ] ++ extraModules;
        }).config;

      singleDiskCfg = evalHost [
        (import ../_lib/disko-layout.nix {
          device = "/dev/disk/by-id/test-disk0";
          efi = true;
        })
      ];

      dualDiskCfg = evalHost [
        (import ../_lib/disko-layout.nix {
          device = "/dev/disk/by-id/test-disk0";
          diskName = "disk0";
          efi = true;
        })
        {
          disko.devices.disk.disk1 = {
            device = "/dev/disk/by-id/test-disk1";
            type = "disk";
            content = {
              type = "gpt";
              partitions = {
                ESP = {
                  size = "512M";
                  type = "EF00";
                  priority = 1;
                  content = {
                    type = "filesystem";
                    format = "vfat";
                  };
                };
                root = {
                  size = "100%";
                  content = {
                    type = "filesystem";
                    format = "ext4";
                  };
                };
              };
            };
          };
        }
      ];

      stubUtilLinux = pkgs.symlinkJoin {
        name = "stub-util-linux";
        paths = [
          (pkgs.writeShellScriptBin "mount" ''
            dest=""
            for arg in "$@"; do dest="$arg"; done
            echo "mount $*" >> "$TEST_LOG"
            mkdir -p "$(dirname "$dest")"
            ln -sfn "$TEST_SECONDARY_DIR" "$dest"
          '')
          (pkgs.writeShellScriptBin "umount" ''
            echo "umount $*" >> "$TEST_LOG"
            rm -f "$1"
          '')
          (pkgs.writeShellScriptBin "lsblk" ''
            if [[ "$*" == *"PKNAME"* ]]; then
              echo "nvme1n1"
            elif [[ "$*" == *"PARTN"* ]]; then
              echo "1"
            fi
          '')
        ];
      };

      stubEfibootmgr = pkgs.writeShellScriptBin "efibootmgr" ''
        echo "efibootmgr $*" >> "$TEST_LOG"
        if [ $# -eq 0 ]; then
          cat "$TEST_EFI_STATE"
        elif [[ "$*" == *"--create"* ]]; then
          cat <<'EOF' > "$TEST_EFI_STATE"
BootCurrent: 0001
BootOrder: 0001,0009
Boot0001* NixOS	HD(1,GPT,1111)/File(\EFI\BOOT\BOOTX64.EFI)
Boot0002* Linux Boot Manager Mirror (disk1-ESP)	HD(1,GPT,2222)/File(\EFI\BOOT\BOOTX64.EFI)
Boot0009* PXE Network	PciRoot(0x0)
EOF
        fi
      '';

      stubBaseInstaller = pkgs.writeShellScript "stub-base-installer" ''
        echo "base-installer $1" >> "$TEST_LOG"
        mkdir -p /tmp/test-primary-esp/EFI/BOOT
        echo "fresh-bootloader-$1" > /tmp/test-primary-esp/EFI/BOOT/BOOTX64.EFI
      '';

      testInstaller = mkInstallRedundantBoot {
        inherit pkgs;
        efiMount = "/tmp/test-primary-esp";
        primaryLabel = "NixOS";
        secondaryEsps = [
          {
            device = "/dev/disk/by-partlabel/disk-disk1-ESP";
            mirrorName = "esp-mirror-1";
            label = "Linux Boot Manager Mirror (disk1-ESP)";
          }
        ];
        baseInstaller = stubBaseInstaller;
        canTouchEfiVariables = true;
        efiArch = "X64";
        utilLinux = stubUtilLinux;
        efibootmgr = stubEfibootmgr;
      };
    in
    {
      checks.esp-boot-redundancy =
        # Single-disk host must NOT be wrapped by esp-boot-redundancy.
        assert !(lib.hasInfix "install-redundant-boot" (toString singleDiskCfg.system.build.installBootLoader));
        # Multi-disk host MUST be wrapped by esp-boot-redundancy.
        assert lib.hasInfix "install-redundant-boot" (toString dualDiskCfg.system.build.installBootLoader);
        pkgs.runCommand "esp-boot-redundancy-check" { } ''
          # Verify the real dual-disk NixOS script targets disk1-ESP and not disk0-ESP.
          grep -qF "disk-disk1-ESP" ${dualDiskCfg.system.build.installBootLoader}
          ! grep -qF "disk-disk0-ESP" ${dualDiskCfg.system.build.installBootLoader}

          # Execute the redundant installer end-to-end with real rclone and stubbed mount/efibootmgr.
          export TEST_LOG="$TMPDIR/test.log"
          export TEST_SECONDARY_DIR="$TMPDIR/secondary-esp"
          export TEST_EFI_STATE="$TMPDIR/efi-state.txt"
          export ESP_MIRROR_ROOT="$TMPDIR/run"

          mkdir -p /tmp/test-primary-esp "$TEST_SECONDARY_DIR/EFI/BOOT" "$ESP_MIRROR_ROOT"
          echo "stale-file" > "$TEST_SECONDARY_DIR/stale.efi"

          cat <<'EOF' > "$TEST_EFI_STATE"
BootCurrent: 0001
BootOrder: 0001,0009
Boot0001* NixOS	HD(1,GPT,1111)/File(\EFI\BOOT\BOOTX64.EFI)
Boot0005* Linux Boot Manager Mirror (disk1-ESP)	HD(1,GPT,old)/File(\EFI\BOOT\BOOTX64.EFI)
Boot0009* PXE Network	PciRoot(0x0)
EOF

          ${lib.getExe testInstaller} /nix/store/fake-toplevel

          grep -qx "base-installer /nix/store/fake-toplevel" "$TEST_LOG"
          grep -qx "fresh-bootloader-/nix/store/fake-toplevel" "$TEST_SECONDARY_DIR/EFI/BOOT/BOOTX64.EFI"
          test ! -e "$TEST_SECONDARY_DIR/stale.efi"
          grep -q "efibootmgr --bootnum 0005 --delete-bootnum" "$TEST_LOG"
          grep -qF 'efibootmgr --create --disk /dev/nvme1n1 --part 1 --label Linux Boot Manager Mirror (disk1-ESP) --loader \EFI\BOOT\BOOTX64.EFI' "$TEST_LOG"
          grep -q "efibootmgr --bootorder 0001,0002,0009" "$TEST_LOG"
          grep -q "^umount $ESP_MIRROR_ROOT/esp-mirror-1$" "$TEST_LOG"

          touch "$out"
        '';
    };
}
