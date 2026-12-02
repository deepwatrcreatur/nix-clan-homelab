"""Standby-first rolling HA upgrade orchestrator for VRRP router pairs (nch-sny.54).

Usage:
  ha-rollout [--dry-run] [--hold-minutes N] [--readiness-timeout S]
             [--handover-timeout S] [--no-handback] [--no-v6-probe]
             [--probe-v4 URL] [--probe-v6 URL]

Environment:
  HA_ROLLOUT_HOSTS   JSON map of VRRP members:
                     {"elitedesk": {"name": ..., "target": ..., "alias": ..., "priority": 100}, ...}
  HA_ROLLOUT_DEPLOY  Path to the fleet-deploy executable used for per-node deploys.
  HA_ROLLOUT_POLL    Poll interval in seconds (default 5).

Sequence:
  1. Discover live VRRP roles at runtime (never assume which node is MASTER).
  2. Deploy the current BACKUP via fleet-deploy (deploy-health before/after).
  3. Gate on `routerctl ha --pair --json` readiness (router-8gk). A failure stops
     here while the old MASTER keeps serving on its known-good generation.
  4. Execute planned handover (`routerctl ha handover`, router-23p) on MASTER
     without stopping keepalived.
  5. Verify IPv4 (and IPv6 unless --no-v6-probe) forwarding from this LAN host.
     On failure, cancel the handover hold and abort before touching the former MASTER.
  6. Deploy the former MASTER (now BACKUP) via fleet-deploy. If this fails, the
     hold stays in place so the broken node does not preempt back.
  7. Wait for pair sync (ignoring only `handover_pinned`) and, unless --no-handback,
     cancel the hold and wait for `ready: true`.
"""

import argparse
import json
import os
import shlex
import subprocess
import sys
import time

SSH_TIMEOUT = int(os.environ.get("HA_ROLLOUT_SSH_TIMEOUT", "30"))
POLL_SECONDS = float(os.environ.get("HA_ROLLOUT_POLL", "5"))
DEFAULT_PROBE_V4 = "https://1.1.1.1/cdn-cgi/trace"
DEFAULT_PROBE_V6 = "https://[2606:4700:4700::1111]/cdn-cgi/trace"


def ssh_run(host, remote_cmd, timeout=SSH_TIMEOUT):
    """Run a command over a fresh, non-multiplexed SSH connection."""
    cmd = [
        "ssh",
        "-o", "BatchMode=yes",
        "-o", "ConnectTimeout=5",
        # WHY: fresh connection per probe avoids stale ControlPersist sessions
        # hiding an SSH outage or routing break across a handover.
        "-o", "ControlMaster=no",
        "-o", "ControlPath=none",
        "-o", f"HostKeyAlias={host['alias']}",
        host["target"],
        remote_cmd,
    ]
    try:
        done = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise RuntimeError(f"SSH to {host['name']} timed out after {timeout}s")
    return done.returncode, done.stdout, done.stderr


def ssh_json(host, remote_cmd, timeout=SSH_TIMEOUT, allow_nonzero=False):
    rc, out, err = ssh_run(host, remote_cmd, timeout=timeout)
    if rc != 0 and not allow_nonzero:
        msg = (err.strip().splitlines() or out.strip().splitlines() or [f"exit {rc}"])[-1]
        raise RuntimeError(f"{host['name']}: `{remote_cmd}` failed (rc={rc}): {msg}")
    try:
        data = json.loads(out)
    except ValueError as exc:
        snippet = (err.strip() or out.strip() or "<empty>")[:200]
        raise RuntimeError(f"{host['name']}: invalid JSON from `{remote_cmd}` (rc={rc}): {snippet}") from exc
    return rc, data


def discover_roles(hosts):
    """Query both VRRP members and return (master, backup, snapshots)."""
    if len(hosts) != 2:
        raise RuntimeError(f"expected exactly 2 VRRP members, found {len(hosts)}: {sorted(hosts)}")

    snapshots = {}
    masters = []
    backups = []
    for name in sorted(hosts):
        host = hosts[name]
        _, data = ssh_json(host, "sudo routerctl ha --json")
        vrrp = data.get("vrrp") or {}
        if not vrrp.get("available") or not vrrp.get("keepalived_active"):
            raise RuntimeError(
                f"{name}: VRRP unavailable or keepalived inactive (reason={vrrp.get('reason')})"
            )
        role = vrrp.get("role")
        snapshots[name] = data
        if role == "master":
            masters.append(host)
        elif role == "backup":
            backups.append(host)
        else:
            raise RuntimeError(f"{name}: unexpected VRRP role {role!r}")

    if len(masters) != 1 or len(backups) != 1:
        roles = {n: (snapshots[n].get("vrrp") or {}).get("role") for n in sorted(snapshots)}
        raise RuntimeError(f"VRRP pair does not have exactly one master and one backup: {roles}")

    return masters[0], backups[0], snapshots


def wait_pair_ready(host, timeout_sec, allow_reasons=()):
    """Poll `routerctl ha --pair --json` on `host` until ready (or only allow_reasons remain)."""
    allowed = set(allow_reasons)
    deadline = time.monotonic() + timeout_sec
    last = None
    last_err = None
    while True:
        try:
            _, data = ssh_json(host, "sudo routerctl ha --pair --json")
            last = data
            last_err = None
            reasons = list(data.get("reasons") or [])
            blocking = [r for r in reasons if r not in allowed]
            if data.get("ready") is True or (allowed and not blocking):
                return data
        except RuntimeError as exc:
            last_err = str(exc)
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        time.sleep(min(POLL_SECONDS, remaining))

    if last is not None:
        reasons = last.get("reasons") or []
        raise RuntimeError(
            f"pair readiness gate timed out after {timeout_sec}s on {host['name']}: "
            f"reasons={reasons}"
        )
    raise RuntimeError(
        f"pair readiness gate timed out after {timeout_sec}s on {host['name']}: {last_err}"
    )


def verify_forwarding(probe_v4, probe_v6, check_v6=True):
    """Verify IPv4 (and optionally IPv6) forwarding from this LAN host."""
    curl_bin = os.environ.get("HA_ROLLOUT_CURL", "curl")
    probes = [("IPv4", ["-4", "-fsS", "--max-time", "10", probe_v4])]
    if check_v6:
        probes.append(("IPv6", ["-6", "-fsS", "--max-time", "10", probe_v6]))

    for label, curl_args in probes:
        cmd = [curl_bin, *curl_args]
        try:
            done = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
        except (OSError, subprocess.TimeoutExpired) as exc:
            raise RuntimeError(f"{label} forwarding probe failed: {exc}") from exc
        if done.returncode != 0:
            err = (done.stderr.strip().splitlines() or [f"curl exited {done.returncode}"])[-1]
            raise RuntimeError(f"{label} forwarding probe failed ({curl_args[-1]}): {err}")


def deploy_node(deploy_bin, host_name):
    """Invoke fleet-deploy for a single node (with its normal before/after health check)."""
    done = subprocess.run([deploy_bin, host_name])
    if done.returncode != 0:
        raise RuntimeError(f"fleet-deploy {host_name} exited {done.returncode}")


def cancel_handover(host):
    """Best-effort cancel of a planned handover hold on `host`."""
    rc, data = ssh_json(host, "sudo routerctl ha handover --cancel --json", allow_nonzero=True)
    if rc != 0 or not data.get("ok"):
        raise RuntimeError(
            f"failed to cancel handover hold on {host['name']} (rc={rc}): {data.get('message')}"
        )
    return data


def parse_args(argv):
    p = argparse.ArgumentParser(
        prog="fleet-deploy --pair",
        description="Standby-first rolling HA upgrade for the VRRP router pair.",
    )
    p.add_argument("--dry-run", action="store_true", help="Discover roles and print plan without deploying")
    p.add_argument("--hold-minutes", type=float, default=15.0, help="Handover hold duration in minutes (default: 15)")
    p.add_argument("--readiness-timeout", type=int, default=180, help="Seconds to wait for pair readiness (default: 180)")
    p.add_argument("--handover-timeout", type=int, default=60, help="Seconds to wait for peer takeover (default: 60)")
    p.add_argument("--no-handback", action="store_true", help="Leave handover hold in place after deploying former MASTER")
    p.add_argument("--no-v6-probe", action="store_true", help="Skip IPv6 forwarding probe after handover")
    p.add_argument("--probe-v4", default=DEFAULT_PROBE_V4, help=f"IPv4 forwarding probe URL (default: {DEFAULT_PROBE_V4})")
    p.add_argument("--probe-v6", default=DEFAULT_PROBE_V6, help=f"IPv6 forwarding probe URL (default: {DEFAULT_PROBE_V6})")
    return p.parse_args(argv)


def run_rollout(args, hosts, deploy_bin):
    print("Step 1/6: Discovering live VRRP roles...")
    master, backup, snapshots = discover_roles(hosts)
    master_gen = snapshots[master["name"]].get("generation")
    backup_gen = snapshots[backup["name"]].get("generation")
    print(f"  MASTER: {master['name']} (gen={master_gen})")
    print(f"  BACKUP: {backup['name']} (gen={backup_gen})")

    if args.dry_run:
        print("\nDry-run plan (no changes made):")
        print(f"  1. {deploy_bin} {backup['name']}  # deploy current BACKUP first")
        print(f"  2. ssh {master['target']} 'sudo routerctl ha --pair --json'  # wait ready=true")
        print(
            f"  3. ssh {master['target']} 'sudo routerctl ha handover "
            f"--hold-minutes {args.hold_minutes:g} --timeout {args.handover_timeout} --json'"
        )
        v6_note = " + IPv6" if not args.no_v6_probe else ""
        print(f"  4. Verify IPv4{v6_note} forwarding from this LAN host")
        print(f"  5. {deploy_bin} {master['name']}  # deploy former MASTER (now BACKUP)")
        if args.no_handback:
            print(f"  6. Verify pair sync; leave hold in place on {master['name']} (--no-handback)")
        else:
            print(f"  6. Verify pair sync, then cancel hold on {master['name']} and confirm ready=true")
        return 0

    # Step 2: Deploy BACKUP while MASTER keeps serving.
    print(f"\nStep 2/6: Deploying BACKUP ({backup['name']})...")
    try:
        deploy_node(deploy_bin, backup["name"])
    except RuntimeError as exc:
        print(
            f"ABORT: BACKUP deploy failed ({exc}). "
            f"MASTER ({master['name']}) was NOT touched and remains on {master_gen}.",
            file=sys.stderr,
        )
        return 1

    # Step 3: Gate on pair readiness before handing over.
    print(f"\nStep 3/6: Waiting for HA pair readiness on MASTER ({master['name']})...")
    try:
        pair_state = wait_pair_ready(master, args.readiness_timeout)
    except RuntimeError as exc:
        print(
            f"ABORT: {exc}. "
            f"MASTER ({master['name']}) was NOT handed over or modified (still on {master_gen}).",
            file=sys.stderr,
        )
        return 1

    local_gen = (pair_state.get("local") or {}).get("generation")
    peer_gen = (pair_state.get("peer") or {}).get("generation")
    if local_gen and peer_gen and local_gen != peer_gen:
        print(f"  Pair READY in mixed-generation window: MASTER={local_gen} BACKUP={peer_gen}")
    else:
        print("  Pair READY.")

    # Step 4: Planned handover (never stops keepalived).
    print(f"\nStep 4/6: Planned handover {master['name']} -> {backup['name']} (hold {args.hold_minutes:g}m)...")
    handover_cmd = (
        f"sudo routerctl ha handover --hold-minutes {args.hold_minutes:g} "
        f"--timeout {args.handover_timeout} --json"
    )
    try:
        rc, res = ssh_json(
            master,
            handover_cmd,
            timeout=max(SSH_TIMEOUT, args.handover_timeout + 15),
            allow_nonzero=True,
        )
        if rc != 0 or not res.get("ok"):
            raise RuntimeError(res.get("message") or f"exit {rc}")
        handed_to = res.get("handed_over_to")
        if handed_to and handed_to != backup["name"]:
            raise RuntimeError(f"handed over to unexpected node {handed_to!r} (expected {backup['name']!r})")
    except RuntimeError as exc:
        print(
            f"ABORT: Planned handover failed ({exc}). "
            f"Former MASTER ({master['name']}) was NOT deployed.",
            file=sys.stderr,
        )
        return 1
    print(f"  Handover OK: {backup['name']} is now MASTER.")

    # Step 5: Verify IPv4/IPv6 forwarding from LAN client before touching former MASTER.
    print("\nStep 5/6: Verifying IPv4/IPv6 forwarding through new MASTER...")
    try:
        verify_forwarding(args.probe_v4, args.probe_v6, check_v6=not args.no_v6_probe)
    except RuntimeError as exc:
        print(
            f"ABORT: Forwarding check failed ({exc}). Restoring known-good node ({master['name']})...",
            file=sys.stderr,
        )
        try:
            cancel_handover(master)
            # WHY: if the newly deployed node has higher VRRP priority than the
            # former MASTER (e.g. elitedesk > router), cancelling the hold alone
            # will not preempt it; explicitly hand service back to the known-good node.
            revert_cmd = (
                f"sudo routerctl ha handover --hold-minutes {args.hold_minutes:g} "
                f"--timeout {args.handover_timeout} --json"
            )
            rc_rev, rev = ssh_json(
                backup,
                revert_cmd,
                timeout=max(SSH_TIMEOUT, args.handover_timeout + 15),
                allow_nonzero=True,
            )
            if rc_rev != 0 or not rev.get("ok"):
                raise RuntimeError(rev.get("message") or f"exit {rc_rev}")
            print(
                f"  Restored MASTER to known-good node ({master['name']}); "
                f"former MASTER was NOT deployed.",
                file=sys.stderr,
            )
        except RuntimeError as cancel_exc:
            print(
                f"  WARNING: Could not automatically restore MASTER to {master['name']}: {cancel_exc}",
                file=sys.stderr,
            )
        return 1
    print("  Forwarding OK.")

    # Step 6: Re-verify roles and hold margin before deploying former MASTER.
    print(f"\nStep 6/6: Deploying former MASTER ({master['name']}, now BACKUP)...")
    try:
        _, m_now = ssh_json(master, "sudo routerctl ha --json")
        m_vrrp = m_now.get("vrrp") or {}
        if m_vrrp.get("role") != "backup":
            raise RuntimeError(
                f"{master['name']} is no longer BACKUP (role={m_vrrp.get('role')}); "
                "refusing to deploy active MASTER"
            )
        hold_until = m_vrrp.get("handover_until")
        if hold_until is not None and (hold_until - time.time()) < 60:
            raise RuntimeError(
                f"handover hold on {master['name']} has <60s remaining; "
                "re-run with a larger --hold-minutes to keep it BACKUP through activation"
            )
        deploy_node(deploy_bin, master["name"])
    except RuntimeError as exc:
        print(
            f"ABORT: Deploy of former MASTER ({master['name']}) failed ({exc}). "
            f"{backup['name']} continues serving as MASTER; handover hold left in place on {master['name']}.",
            file=sys.stderr,
        )
        return 1

    # Wait for the newly deployed former MASTER to sync with the current MASTER.
    print(f"\nVerifying pair sync after deploying {master['name']}...")
    try:
        wait_pair_ready(backup, args.readiness_timeout, allow_reasons=("handover_pinned",))
    except RuntimeError as exc:
        print(
            f"WARNING: Pair sync check after deploying {master['name']} failed ({exc}). "
            f"Leaving handover hold in place on {master['name']} so {backup['name']} stays MASTER.",
            file=sys.stderr,
        )
        return 1

    if args.no_handback:
        cancel_cmd = (
            f"ssh -o HostKeyAlias={shlex.quote(master['alias'])} "
            f"{shlex.quote(master['target'])} 'sudo routerctl ha handover --cancel --json'"
        )
        print(f"\nRollout complete (--no-handback). {backup['name']} remains MASTER until hold expires.")
        print(f"To restore normal priority early:\n  {cancel_cmd}")
        return 0

    print(f"\nLifting handover hold on {master['name']} and confirming pair readiness...")
    try:
        cancel_handover(master)
        wait_pair_ready(backup, args.readiness_timeout)
    except RuntimeError as exc:
        print(f"WARNING: Hand-back verification failed: {exc}", file=sys.stderr)
        return 1

    print(f"\nRolling HA upgrade complete: {backup['name']} and {master['name']} are both updated and READY.")
    return 0


def main(argv):
    args = parse_args(argv[1:])
    hosts_raw = os.environ.get("HA_ROLLOUT_HOSTS")
    deploy_bin = os.environ.get("HA_ROLLOUT_DEPLOY")
    if not hosts_raw or not deploy_bin:
        print("ha-rollout: HA_ROLLOUT_HOSTS and HA_ROLLOUT_DEPLOY must be set.", file=sys.stderr)
        return 2
    try:
        hosts = json.loads(hosts_raw)
        return run_rollout(args, hosts, deploy_bin)
    except RuntimeError as exc:
        print(f"ha-rollout: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
