# WHY: on 2026-12-22 pyrite's WindowServer was killed with OS_REASON_PORT_SPACE
# (0xc40000000004aaaa, 305,834 Mach ports), and both Bluetooth-less hackintoshes
# (pyrite and amethyst) hit a 31s bluetoothd crash loop leaking Mach ports
# (docs/darwin-mach-ports.md).
{ pkgs, ... }:
let
  logDir = "/var/log/mach-port-monitor";

  # INVARIANT: fleet-deploy's macOS health check treats any nix-darwin launchd
  # job whose last run exited non-zero as failed, so transient probe failures
  # must not fail this script.
  machPortMonitor = pkgs.writeShellApplication {
    name = "mach-port-monitor";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.gzip
    ];
    text = ''
      umask 022
      dir=${logDir}
      mkdir -p "$dir"

      summary="$dir/summary.csv"
      processes="$dir/processes.csv"
      state_file="$dir/last-lsmp-tier"

      [ -e "$summary" ] || echo "time,ws_pid,ws_ports,ws_rss_kb,bluetoothd_runs,idle_sec,console_locked,screensaver_running" > "$summary"
      [ -e "$processes" ] || echo "time,pid,command,ports,mem" > "$processes"

      now=$(date -Iseconds)
      ws_pid=$(/usr/bin/pgrep -x WindowServer 2>/dev/null | head -n 1 || true)
      ws_rss_kb=0
      ws_ports=0
      if [ -n "$ws_pid" ]; then
        ws_rss_kb=$(/bin/ps -o rss= -p "$ws_pid" 2>/dev/null | awk '{print $1 + 0; exit}' || true)
        ws_rss_kb=''${ws_rss_kb:-0}
        ws_ports=$(/usr/bin/top -l 1 -pid "$ws_pid" -stats pid,ports 2>/dev/null | awk -v pid="$ws_pid" '$1 == pid { gsub(/[+-]$/, "", $2); print $2 + 0; exit }' || true)
        ws_ports=''${ws_ports:-0}
      fi

      bt_runs=$(/bin/launchctl print system/com.apple.bluetoothd 2>/dev/null | awk '/^[[:space:]]*runs =/ { print $3 + 0; exit }' || true)
      bt_runs=''${bt_runs:-0}

      idle_sec=$(/usr/sbin/ioreg -rd1 -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ { printf "%d\n", $NF / 1000000000; exit }' || true)
      idle_sec=''${idle_sec:-0}

      console_locked=$(/usr/sbin/ioreg -rd1 -c IORegistryEntry -n Root 2>/dev/null | awk -F'= ' '/IOConsoleLocked/ { gsub(/[[:space:]]/, "", $2); print $2; exit }' || true)
      console_locked=''${console_locked:-unknown}

      if /usr/bin/pgrep -x "Computer Name" >/dev/null 2>&1 || /usr/bin/pgrep -x ScreenSaverEngine >/dev/null 2>&1; then
        saver=1
      else
        saver=0
      fi

      echo "$now,''${ws_pid:-0},$ws_ports,$ws_rss_kb,$bt_runs,$idle_sec,$console_locked,$saver" >> "$summary"

      top_rows=$(/usr/bin/top -l 1 -n 20 -o ports -stats pid,ports,mem,command 2>/dev/null | awk -v now="$now" '
        found && $1 ~ /^[0-9]+$/ {
          pid = $1
          ports = $2; gsub(/[+-]$/, "", ports)
          mem = $3; gsub(/[+-]$/, "", mem)
          cmd = ""
          for (i = 4; i <= NF; i++) cmd = (cmd == "" ? $i : cmd " " $i)
          gsub(/[[:space:]]+$/, "", cmd)
          gsub(/[,"]/, "_", cmd)
          printf "%s,%s,%s,%s,%s\n", now, pid, cmd, ports, mem
        }
        /^PID[[:space:]]+#PORTS/ { found = 1 }
      ' || true)

      if [ -n "$top_rows" ]; then
        printf '%s\n' "$top_rows" >> "$processes"
      fi

      # WHY: always record WindowServer even when it sits below the top 20.
      if [ -n "$ws_pid" ] && ! printf '%s\n' "$top_rows" | awk -F, -v pid="$ws_pid" '$2 == pid { found = 1 } END { exit !found }'; then
        echo "$now,$ws_pid,WindowServer,$ws_ports,''${ws_rss_kb}K" >> "$processes"
      fi

      # WHY: lsmp needs root and dumps every Mach port held by WindowServer;
      # capture once per threshold crossing per PID to identify the leaking
      # client before hitting the 305,834-port kernel ceiling.
      if [ -n "$ws_pid" ] && [ "$ws_ports" -ge 20000 ]; then
        tier=0
        for limit in 20000 50000 100000 150000 200000 250000; do
          if [ "$ws_ports" -ge "$limit" ]; then
            tier=$limit
          fi
        done

        prev_pid=""
        prev_tier=0
        if [ -r "$state_file" ]; then
          read -r prev_pid prev_tier < "$state_file" || true
        fi

        if [ "$ws_pid" != "$prev_pid" ] || [ "$tier" -gt "''${prev_tier:-0}" ]; then
          stamp=$(date +%Y%m%dT%H%M%S)
          snap="$dir/ws-lsmp-''${stamp}-pid''${ws_pid}-''${ws_ports}.txt.gz"
          if /usr/bin/lsmp -p "$ws_pid" 2>/dev/null | gzip -c > "$snap.tmp"; then
            mv "$snap.tmp" "$snap"
            printf '%s %s\n' "$ws_pid" "$tier" > "$state_file"
          else
            rm -f "$snap.tmp"
          fi
        fi
      fi
    '';
  };

  machPortsReport = pkgs.writeShellApplication {
    name = "mach-ports-report";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.gawk
    ];
    text = ''
      hours=''${1:-24}
      case "$hours" in
        "" | *[!0-9]*)
          echo "usage: mach-ports-report [hours]  (default 24)" >&2
          exit 2
          ;;
      esac

      dir=${logDir}
      if [ ! -e "$dir/summary.csv" ]; then
        echo "no samples yet in $dir" >&2
        exit 1
      fi

      since=$(date -Iseconds -d "$hours hours ago")

      echo "WindowServer and bluetoothd, last $hours h (limit = 305,834 Mach ports/task)"
      awk -F, -v since="$since" '
        NR == 1 {
          printf "%-16s %6s %8s %7s %8s %7s %6s %5s\n", "time", "ws_pid", "ws_ports", "ws_mb", "bt_runs", "idle_s", "locked", "saver"
          next
        }
        $1 >= since { row[++n] = $0 }
        END {
          step = n > 24 ? n / 24 : 1
          for (i = 1; i <= n; i++) {
            if (i < n && int(i / step) == int((i - 1) / step)) continue
            split(row[i], c, ",")
            printf "%-16s %6s %8d %7d %8d %7d %6s %5s\n",
              substr(c[1], 1, 16), c[2], c[3], c[4] / 1024, c[5], c[6], c[7], c[8]
          }
        }' "$dir/summary.csv"

      echo
      echo "Per process Mach ports, largest growth first"
      printf '%9s %8s  %-16s %-16s %s\n' growth now first-seen last-seen process
      awk -F, -v since="$since" '
        NR > 1 && $1 >= since {
          k = $3 " (" $2 ")"
          p = $4 + 0
          if (!(k in first)) { first[k] = p; from[k] = $1 }
          last[k] = p
          to[k] = $1
        }
        END {
          for (k in last)
            printf "%+9d %8d  %-16s %-16s %s\n", last[k] - first[k], last[k],
              substr(from[k], 1, 16), substr(to[k], 1, 16), k
        }' "$dir/processes.csv" | sort -rn | awk 'NR <= 15'

      snaps=$(find "$dir" -maxdepth 1 -name 'ws-lsmp-*.txt.gz' 2>/dev/null | sort -r | head -n 10 || true)
      if [ -n "$snaps" ]; then
        echo
        echo "Captured WindowServer lsmp snapshots (latest 10):"
        printf '%s\n' "$snaps"
      fi
    '';
  };
in
{
  environment.systemPackages = [ machPortsReport ];

  launchd.daemons.mach-port-monitor = {
    serviceConfig = {
      # WHY: /nix is a separate APFS volume that may not be mounted yet when
      # launchd fires RunAtLoad at early boot; pointing ProgramArguments directly
      # at /nix/store fails with EX_CONFIG (78) and stops StartInterval. Calling
      # /bin/sh (on /) lets the daemon wait for /nix or exit 0 so the 5-minute
      # interval survives reboots.
      ProgramArguments = [
        "/bin/sh"
        "-c"
        "i=0; while [ ! -x ${machPortMonitor}/bin/mach-port-monitor ] && [ $i -lt 30 ]; do /bin/sleep 1; i=$((i+1)); done; [ -x ${machPortMonitor}/bin/mach-port-monitor ] && exec ${machPortMonitor}/bin/mach-port-monitor; exit 0"
      ];
      RunAtLoad = true;
      StartInterval = 300;
      # WHY: launchd requires StandardErrorPath's parent directory to exist
      # before loading the plist; /var/log always exists on first deploy.
      StandardErrorPath = "/var/log/mach-port-monitor.err";
    };
  };
}
