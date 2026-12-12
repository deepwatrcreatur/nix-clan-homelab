"""Show which migrated hosts lag this checkout or need a reboot.

Usage: fleet-status [HOST...]

Read-only. For each host it compares the running system with the one this
checkout evaluates to (no build), and reads the booted kernel and initrd, the
time of the last switch and the failed units over one SSH connection.
FLEET_STATUS_HOSTS (set by the Nix wrapper) is a JSON object
{host: {"target": "user@addr", "alias": "host key alias", "flake": ".",
"class": "nixos" | "darwin"}};
"flake" is the flake fleet-deploy builds the host from (emerald's is
./nix-ci-worker).

Exit status: 0 when every host is current, booted into its current kernel,
and has no failed units; 1 otherwise; 2 on bad usage. Containers (LXC) run
their host's kernel, so their REBOOT column reads "n/a (container)" and never
counts toward exit 1. nix-darwin hosts ("class": "darwin") have no booted
kernel to compare, so theirs reads "n/a (darwin)"; their failed units are
launchd jobs whose last run exited non-zero.
"""

import json
import os
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor


# WHY: launchd has no failed state; a nix-darwin or Home Manager job whose
# last run exited non-zero (launchctl's second column) is the nearest match.
# INVARIANT: identical in scripts/deploy-health.py (checks.launchd-failed-rule).
DARWIN_FAILED = r"""
launchd_failed() {
  { launchctl print system; launchctl print "gui/$(id -u)" 2>/dev/null; } |
    awk '/^\tservices = \{/ { f = 1; next } f && /^\t\}/ { f = 0 }
      f && $3 ~ /^org\.(nixos|nix-community\.home)\./ && $2 != "0" && $2 != "-" { print $3 }' |
    sort -u | paste -sd, -
}
"""
# WHY: one connection per host, printing key=value lines, so a slow or
# half-broken host cannot leave the output half-parsed.
# WHY: macOS has no booted-system, kernel or systemd; it reports its system,
# last switch and launchd failures (the same rule as deploy-health).
REMOTE = DARWIN_FAILED + r"""
if [ "$(uname -s)" = Darwin ]; then
  PATH=/run/current-system/sw/bin:/usr/bin:/bin
  echo "os=darwin"
  echo "current=$(readlink /run/current-system)"
  echo "switched=$(stat -f %m /nix/var/nix/profiles/system)"
  if launchctl print system >/dev/null 2>&1; then
    echo "failed=$(launchd_failed)"
  else
    echo "failed_query=error"
  fi
  exit 0
fi
PATH=/run/current-system/sw/bin
echo "current=$(readlink -f /run/current-system)"
echo "booted_kernel=$(readlink -f /run/booted-system/kernel)"
echo "current_kernel=$(readlink -f /run/current-system/kernel)"
echo "booted_initrd=$(readlink -f /run/booted-system/initrd)"
echo "current_initrd=$(readlink -f /run/current-system/initrd)"
echo "switched=$(stat -c %Y /nix/var/nix/profiles/system)"
# WHY: containers run their host's kernel; their closure's kernel is never
# booted, so a kernel or initrd difference there needs no reboot (nch-gdw).
echo "container=$(systemd-detect-virt --container 2>/dev/null)"
# GOTCHA: test systemctl's own status; inside a pipeline and echo a failed
# query would look like "no failed units".
if units=$(systemctl list-units --failed --plain --no-legend --no-pager); then
  echo "failed=$(printf '%s\n' "$units" | cut -d' ' -f1 | paste -sd, -)"
else
  echo "failed_query=error"
fi
"""
SSH_TIMEOUT = 20
DARWIN = "n/a (darwin)"
BOOT_FACTS = ("booted_kernel", "current_kernel", "booted_initrd", "current_initrd")
CONTAINER = "n/a (container)"


def read_host(name, host):
    """Return the host's key=value facts, or {"error": reason}."""
    command = [
        "ssh",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=5",
        "-o", f"HostKeyAlias={host['alias']}",
        # WHY: the script goes to sh on stdin; the login shell may be fish (the Macs).
        host["target"],
        "sh", "-s",
    ]
    try:
        done = subprocess.run(
            command, input=REMOTE, capture_output=True, text=True, timeout=SSH_TIMEOUT
        )
    except subprocess.TimeoutExpired:
        return {"error": f"no answer in {SSH_TIMEOUT}s"}
    if done.returncode != 0:
        last = (done.stderr.strip().splitlines() or [f"ssh exited {done.returncode}"])[-1]
        return {"error": last}
    facts = dict(line.split("=", 1) for line in done.stdout.splitlines() if "=" in line)
    if not facts.get("current", "").startswith("/nix/store/"):
        return {"error": "could not read /run/current-system"}
    return facts


def repo_root():
    try:
        done = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"],
            capture_output=True, text=True,
        )
        if done.returncode == 0 and done.stdout.strip():
            return done.stdout.strip()
    except OSError:
        pass
    return os.getcwd()


def expected_toplevels(names, hosts_map=None):
    """Evaluate (not build) each host's system in this checkout (or its deployFlake)."""
    groups: dict[tuple[str | None, str], list[str]] = {}
    for n in names:
        entry = (hosts_map or {}).get(n, {})
        sub = entry.get("deployFlake") or None
        # WHY: nix-darwin machines are darwinConfigurations (clan machineClass).
        attr = "darwinConfigurations" if entry.get("class") == "darwin" else "nixosConfigurations"
        groups.setdefault((sub, attr), []).append(n)

    root = repo_root() if any(sub is not None for sub, _ in groups) else "."
    result = {}
    for (sub, attr), group_names in groups.items():
        hosts = " ".join(json.dumps(n) for n in group_names)
        apply = (
            "cs: builtins.listToAttrs (map (n: { name = n; "
            "value = cs.${n}.config.system.build.toplevel.outPath; }) [ " + hosts + " ])"
        )
        if sub is None:
            cmd = ["nix", "eval", "--json", f".#{attr}", "--apply", apply]
        else:
            flake_dir = os.path.join(root, sub)
            if not os.path.isfile(os.path.join(flake_dir, "flake.nix")):
                raise SystemExit(
                    f"fleet-status: host(s) {', '.join(group_names)} require sub-flake "
                    f"{flake_dir}/flake.nix (refusing to fall back to root flake)"
                )
            cmd = [
                "nix", "eval", "--json",
                "--override-input", "homelab", f"path:{root}",
                f"{flake_dir}#{attr}", "--apply", apply,
            ]
        done = subprocess.run(cmd, capture_output=True, text=True)
        if done.returncode != 0:
            sys.stderr.write(done.stderr)
            raise SystemExit("fleet-status: evaluating this checkout failed")
        result.update(json.loads(done.stdout))
    return result


def ago(seconds):
    for unit, size in (("d", 86400), ("h", 3600), ("m", 60)):
        if seconds >= size:
            return f"{seconds // size}{unit} ago"
    return "just now"


def assess(facts, expected, now):
    """Return (row cells, needs attention) for one host."""
    if "error" in facts:
        return ["unreachable", "-", "-", facts["error"]], True
    state = "current" if facts["current"] == expected else "behind"
    boot = [facts.get(k, "") for k in BOOT_FACTS]
    if facts.get("os") == "darwin":
        reboot = DARWIN
    elif facts.get("container", "") not in ("", "none"):
        reboot = CONTAINER
    elif not all(boot):
        reboot = "unknown"
    elif boot[0] != boot[1] or boot[2] != boot[3]:
        reboot = "needed"
    else:
        reboot = "no"
    try:
        switched = ago(max(0, now - int(facts.get("switched", ""))))
    except ValueError:
        switched = "?"
    # WHY: a fact that could not be read is unknown, never healthy.
    if "failed_query" in facts or "failed" not in facts:
        failed = "unknown (systemctl failed)"
    else:
        failed = facts["failed"] or "none"
    cells = [state, reboot, switched, failed]
    return cells, state != "current" or reboot not in ("no", CONTAINER, DARWIN) or failed != "none"


def table(rows):
    header = ["HOST", "SYSTEM", "REBOOT", "LAST SWITCH", "FAILED UNITS"]
    widths = [max(len(r[i]) for r in [header, *rows]) for i in range(len(header) - 1)]
    return [
        "  ".join(c.ljust(w) for c, w in zip(r, widths)) + "  " + r[-1]
        for r in [header, *rows]
    ]


def main(argv):
    hosts = json.loads(os.environ["FLEET_STATUS_HOSTS"])
    names = argv[1:] or sorted(hosts)
    if any(n.startswith("-") for n in names):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    unknown = [n for n in names if n not in hosts]
    if unknown:
        print(f"Not a migrated Clan machine: {', '.join(unknown)}", file=sys.stderr)
        return 2
    with ThreadPoolExecutor(max_workers=len(names)) as pool:
        reads = {n: pool.submit(read_host, n, hosts[n]) for n in names}
        expected = expected_toplevels(names, hosts)
        facts = {n: f.result() for n, f in reads.items()}
    now = int(time.time())
    rows, attention = [], False
    for name in names:
        cells, flag = assess(facts[name], expected[name], now)
        rows.append([name, *cells])
        attention |= flag
    print("\n".join(table(rows)))
    print("SYSTEM compares with this checkout; behind means `fleet-deploy <host>` would change it.")
    return 1 if attention else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
