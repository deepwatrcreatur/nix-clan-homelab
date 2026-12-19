{ den, inputs, ... }:
{
  den.aspects.desktop-niri-cosmic-fallback.includes = [ den.aspects.desktop-disks ];
  den.aspects.desktop-niri-cosmic-fallback.nixos =
    {
      lib,
      pkgs,
      ...
    }:
    let
      # WHY: greetd can start the
      # session before connectors appear, which leaves a black screen.
      niriSessionCommand = pkgs.writeShellScript "niri-session-greetd" ''
        set -eu

        for _ in $(seq 1 50); do
          if ls /sys/class/drm/card*-*/status >/dev/null 2>&1 \
            && grep -q "^connected$" /sys/class/drm/card*-*/status 2>/dev/null; then
            break
          fi
          sleep 0.2
        done

        exec ${pkgs.niri}/bin/niri-session
      '';

      greeterCommand = pkgs.writeShellScript "niri-greetd-greeter" ''
        set -eu
        exec ${pkgs.tuigreet}/bin/tuigreet \
          --time \
          --remember \
          --cmd ${lib.escapeShellArg (toString niriSessionCommand)}
      '';

      # WHY: collect comparable samples for investigating the
      # COSMIC memory growth that prompted the switch.
      trialMetrics = pkgs.writeShellScript "niri-trial-metrics" ''
        set -u
        export PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.gawk
            pkgs.procps
          ]
        }

        dir="$HOME/.local/state/niri-trial"
        file="$dir/metrics.csv"
        mkdir -p "$dir"
        [ -e "$file" ] || echo "time,niri_pid,niri_rss_kb,niri_cpu_ticks,noctalia_rss_kb,vram_used_b" > "$file"

        pid=$(pgrep -o -x niri || true)
        rss=""
        ticks=""
        if [ -n "$pid" ]; then
          rss=$(awk '/^VmRSS:/{print $2}' "/proc/$pid/status" 2>/dev/null || true)
          ticks=$(awk '{print $14 + $15}' "/proc/$pid/stat" 2>/dev/null || true)
        fi
        # GOTCHA: the Nix wrapper renames the process, and comm is cut to 15 characters.
        noctalia=$(ps -C noctalia,.noctalia-wrapp -o rss= 2>/dev/null | awk '{s += $1} END {print s + 0}')
        vram=$(cat /sys/class/drm/card*/device/mem_info_vram_used 2>/dev/null | head -1 || true)

        now=$(date -Iseconds)
        echo "$now,$pid,$rss,$ticks,$noctalia,$vram" >> "$file"

        # WHY: leaked GPU buffers count towards no process's RSS
        # (docs/niri-gpu-memory.md).
        totals="$dir/gpu-totals.csv"
        [ -e "$totals" ] || echo "time,vram_used_kb,gtt_used_kb,shmem_kb,swap_used_kb" > "$totals"
        gtt=$(cat /sys/class/drm/card*/device/mem_info_gtt_used 2>/dev/null | head -1 || true)
        awk -v now="$now" -v vram="''${vram:-0}" -v gtt="''${gtt:-0}" '
          { v[$1] = $2 }
          END {
            printf "%s,%d,%d,%d,%d\n", now, vram / 1024, gtt / 1024,
              v["Shmem:"], v["SwapTotal:"] - v["SwapFree:"]
          }' /proc/meminfo >> "$totals"

        processes="$dir/gpu-processes.csv"
        [ -e "$processes" ] || echo "time,pid,comm,vram_kb,gtt_kb,cpu_kb,shared_kb" > "$processes"
        # GOTCHA: duplicated fds repeat one DRM client's counters, so count each
        # client once. Paths go through stdin to stay clear of ARG_MAX.
        printf '%s\n' /proc/[0-9]*/fdinfo/* | awk -v now="$now" '
          function kb(value, unit) {
            return unit == "MiB" ? value * 1024 : unit == "KiB" ? value : value / 1024
          }
          {
            path = $0
            split(path, part, "/")
            pid = part[3]
            client = dev = ""
            split("", mem)
            while ((getline line < path) > 0) {
              if (line !~ /^drm-/) continue
              split(line, f, /[ \t]+/)
              if (f[1] == "drm-client-id:") client = f[2]
              else if (f[1] == "drm-pdev:") dev = f[2]
              else if (f[1] ~ /^drm-(total|shared)-/) mem[f[1]] = kb(f[2], f[3])
            }
            close(path)
            if (client == "" || seen[dev, client]++) next
            vram[pid] += mem["drm-total-vram:"]
            gtt[pid] += mem["drm-total-gtt:"]
            cpu[pid] += mem["drm-total-cpu:"]
            shared[pid] += mem["drm-shared-vram:"] + mem["drm-shared-gtt:"] + mem["drm-shared-cpu:"]
          }
          END {
            for (pid in vram) {
              # WHY: keep zero samples, so freed memory does not read as growth.
              comm = ""
              getline comm < ("/proc/" pid "/comm")
              gsub(/[,"]/, "_", comm)
              printf "%s,%d,%s,%d,%d,%d,%d\n", now, pid, comm, vram[pid], gtt[pid], cpu[pid], shared[pid]
            }
          }' >> "$processes"
      '';

      gpuMemoryReport = pkgs.writeShellApplication {
        name = "gpu-memory-report";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gawk
        ];
        text = ''
          hours=''${1:-24}
          case "$hours" in
            "" | *[!0-9]*)
              echo "usage: gpu-memory-report [hours]  (default 24)" >&2
              exit 2
              ;;
          esac
          dir="$HOME/.local/state/niri-trial"
          if [ ! -e "$dir/gpu-totals.csv" ]; then
            echo "no samples yet in $dir" >&2
            exit 1
          fi
          since=$(date -Iseconds -d "$hours hours ago")

          echo "Whole system, MiB, last $hours h (gtt = GPU buffers in RAM)"
          awk -F, -v since="$since" '
            NR == 1 { printf "%-16s %8s %8s %8s %8s\n", "time", "vram", "gtt", "shmem", "swap"; next }
            $1 >= since { row[++n] = $0 }
            END {
              step = n > 24 ? n / 24 : 1
              for (i = 1; i <= n; i++) {
                if (i < n && int(i / step) == int((i - 1) / step)) continue
                split(row[i], c, ",")
                printf "%-16s %8d %8d %8d %8d\n", substr(c[1], 1, 16), c[2] / 1024, c[3] / 1024, c[4] / 1024, c[5] / 1024
              }
            }' "$dir/gpu-totals.csv"

          echo
          echo "Per process, MiB, largest growth first"
          printf '%9s %8s  %-16s %-16s %s\n' growth now first-seen last-seen process
          awk -F, -v since="$since" '
            NR > 1 && $1 >= since {
              k = $3 " (" $2 ")"
              t = $4 + $5 + $6
              if (!(k in first)) { first[k] = t; from[k] = $1 }
              last[k] = t
              to[k] = $1
            }
            END {
              for (k in last)
                printf "%+9d %8d  %-16s %-16s %s\n", (last[k] - first[k]) / 1024, last[k] / 1024,
                  substr(from[k], 1, 16), substr(to[k], 1, 16), k
            }' "$dir/gpu-processes.csv" | sort -rn | awk 'NR <= 15'
        '';
      };
    in
    {
      imports = [
        (import ../_nixos/workstation-niri.nix { inherit inputs; })
        (import ../_nixos/desktop-noctalia.nix { inherit inputs; })
      ];

      # INVARIANT: priority 60 overrides the Niri defaults and yields to COSMIC's mkForce.
      services.greetd.settings = {
        initial_session.command = lib.mkOverride 60 (toString niriSessionCommand);
        default_session.command = lib.mkOverride 60 (toString greeterCommand);
      };

      specialisation.cosmic.configuration = {
        imports = [ ../_nixos/desktop-cosmic.nix ];

        system.nixos.tags = [ "cosmic" ];

        programs.niri.enable = lib.mkForce false;

        # WHY: replace the inherited portal list to give COSMIC priority.
        xdg.portal.config.common.default = lib.mkForce [
          "cosmic"
          "gtk"
        ];
      };

      environment.systemPackages = [ gpuMemoryReport ];

      systemd.user.services.niri-trial-metrics = {
        description = "Record Niri trial resource usage";
        # WHY: the greeter's user manager runs this timer too, but has no writable home.
        unitConfig.ConditionUser = "!@system";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = toString trialMetrics;
        };
      };

      systemd.user.timers.niri-trial-metrics = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "5m";
          OnUnitActiveSec = "5m";
        };
      };

      home-manager.users.deepwatrcreatur = {
        # WHY: this host's terminal binds use Ghostty; nothing else installs it.
        home.packages = [ pkgs.ghostty ];
        programs.niri.settings = {
          outputs."HDMI-A-1".scale = 1.0;
          animations.slowdown = lib.mkForce 0.6;
          layout.shadow.enable = lib.mkForce false;

          binds = {
            "Mod+Return".action = lib.mkForce { spawn = [ "${pkgs.ghostty}/bin/ghostty" ]; };
            "Mod+E".action = lib.mkForce { spawn = [ "${pkgs.ghostty}/bin/ghostty" ]; };
            # Vicinae alongside Noctalia's launcher (Mod+Space); same key as on
            # the Plasma hosts.
            "Alt+Space".action.spawn = [
              "${pkgs.vicinae}/bin/vicinae"
              "toggle"
            ];
          };
        };

        # `vicinae toggle` needs the server running.
        programs.vicinae = {
          enable = true;
          systemd.enable = true;
        };

        programs.noctalia.settings = {
          shell.panel.transparency_mode = lib.mkForce "solid";
          # WHY: other templates write GTK, Qt and starship config outside Home Manager,
          # which would carry over when booting into the COSMIC specialisation.
          theme.templates.builtin_ids = lib.mkForce [ "niri" ];
        };
      };
    };
}
