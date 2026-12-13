"""Tests for scripts/ha-rollout.py and `fleet-deploy --pair` (nch-sny.54).

Usage: ha-rollout.py SCRIPT FLEET_DEPLOY
"""

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest

script = sys.argv.pop(1)
fleet_deploy = sys.argv.pop(1)

GEN_OLD = "/nix/store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-nixos-system-old"
GEN_NEW = "/nix/store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-nixos-system-new"

HOSTS = {
    "elitedesk": {
        "name": "elitedesk",
        "target": "deepwatrcreatur@10.10.10.4",
        "alias": "elitedesk.lan",
        "priority": 100,
    },
    "router": {
        "name": "router",
        "target": "deepwatrcreatur@10.10.10.2",
        "alias": "router.lan",
        "priority": 50,
    },
}


def write_executable(path, content):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(content)
    os.chmod(path, os.stat(path).st_mode | stat.S_IEXEC)


class FakePairHarness:
    """Stateful fake SSH + deploy + curl harness for ha-rollout integration tests."""

    def __init__(self, initial_state):
        self.dir = tempfile.mkdtemp()
        self.bin_dir = os.path.join(self.dir, "bin")
        os.mkdir(self.bin_dir)
        self.state_file = os.path.join(self.dir, "state.json")
        self.log_file = os.path.join(self.dir, "events.log")
        self.save_state(initial_state)

        # Fake SSH dispatches routerctl ha commands against state.json.
        write_executable(
            os.path.join(self.bin_dir, "ssh"),
            f"""#!{sys.executable}
import json, sys

state_file = {self.state_file!r}
log_file = {self.log_file!r}

with open(state_file) as f:
    st = json.load(f)

args = sys.argv[1:]
# Extract target (first non-option arg after -o <val>) and remote command.
i = 0
target = None
while i < len(args):
    if args[i] == "-o":
        i += 2
        continue
    target = args[i]
    cmd = " ".join(args[i+1:])
    break

host = None
for name, info in st["hosts"].items():
    if info["target"] == target:
        host = name
        break

with open(log_file, "a") as lf:
    lf.write(f"ssh {{host}} {{cmd}}\\n")

peer = [n for n in st["hosts"] if n != host][0]

def node_ha(n):
    h = st["hosts"][n]
    return {{
        "schema_version": 1,
        "node": n,
        "generation": h["generation"],
        "vrrp": {{
            "available": True,
            "reason": None,
            "role": h["role"],
            "keepalived_active": h.get("keepalived_active", True),
            "handover_pinned": h.get("handover_pinned", False),
        }},
    }}

if cmd == "sudo routerctl ha --json":
    print(json.dumps(node_ha(host)))
    sys.exit(0)

if cmd == "sudo routerctl ha --pair --json":
    reasons = list(st.get("pair_reasons", []))
    if st["hosts"][host].get("handover_pinned") or st["hosts"][peer].get("handover_pinned"):
        if "handover_pinned" not in reasons:
            reasons.append("handover_pinned")
    ready = len(reasons) == 0
    payload = {{
        "schema_version": 1,
        "ready": ready,
        "reasons": reasons,
        "peer_reachable": True,
        "local": node_ha(host),
        "peer": node_ha(peer),
    }}
    print(json.dumps(payload))
    sys.exit(0)

if cmd.startswith("sudo routerctl ha handover --cancel"):
    st["hosts"][host]["handover_pinned"] = False
    with open(state_file, "w") as f:
        json.dump(st, f)
    print(json.dumps({{"schema_version": 1, "ok": True, "action": "cancel", "message": "cancelled"}}))
    sys.exit(0)

if cmd.startswith("sudo routerctl ha handover "):
    if st.get("handover_fail"):
        print(json.dumps({{"schema_version": 1, "ok": False, "message": "peer WAN not ready"}}))
        sys.exit(1)
    st["hosts"][host]["role"] = "backup"
    st["hosts"][host]["handover_pinned"] = True
    st["hosts"][peer]["role"] = "master"
    with open(state_file, "w") as f:
        json.dump(st, f)
    print(json.dumps({{
        "schema_version": 1,
        "ok": True,
        "action": "handover",
        "handed_over_to": peer,
        "keepalived_active": True,
        "message": f"handed over to {{peer}}",
    }}))
    sys.exit(0)

print(f"unexpected ssh command: {{cmd}}", file=sys.stderr)
sys.exit(2)
""",
        )

        # Fake fleet-deploy updates the target node's generation (or fails if configured).
        self.deploy_bin = os.path.join(self.bin_dir, "fake-fleet-deploy")
        write_executable(
            self.deploy_bin,
            f"""#!{sys.executable}
import json, sys

state_file = {self.state_file!r}
log_file = {self.log_file!r}
host = sys.argv[1]

with open(state_file) as f:
    st = json.load(f)

with open(log_file, "a") as lf:
    lf.write(f"deploy {{host}}\\n")

if host in st.get("fail_deploy", []):
    print(f"deploy of {{host}} failed (simulated broken generation)", file=sys.stderr)
    sys.exit(1)

st["hosts"][host]["generation"] = {GEN_NEW!r}
if host in st.get("post_deploy_pair_reasons", {{}}):
    st["pair_reasons"] = st["post_deploy_pair_reasons"][host]
with open(state_file, "w") as f:
    json.dump(st, f)
sys.exit(0)
""",
        )

        # Fake curl checks IPv4/IPv6 forwarding probes.
        self.curl_bin = os.path.join(self.bin_dir, "fake-curl")
        write_executable(
            self.curl_bin,
            f"""#!{sys.executable}
import json, sys

state_file = {self.state_file!r}
log_file = {self.log_file!r}

with open(state_file) as f:
    st = json.load(f)

family = "v6" if "-6" in sys.argv else "v4"
with open(log_file, "a") as lf:
    lf.write(f"probe {{family}}\\n")

if family in st.get("fail_probes", []):
    print(f"simulated {{family}} forwarding failure", file=sys.stderr)
    sys.exit(7)
print("ok")
sys.exit(0)
""",
        )

    def save_state(self, state):
        with open(self.state_file, "w", encoding="utf-8") as handle:
            json.dump(state, handle)

    def load_state(self):
        with open(self.state_file, encoding="utf-8") as handle:
            return json.load(handle)

    def events(self):
        if not os.path.exists(self.log_file):
            return []
        with open(self.log_file, encoding="utf-8") as handle:
            return [line.strip() for line in handle if line.strip()]

    def run(self, *args, use_wrapper=False):
        env = {
            **os.environ,
            "PATH": self.bin_dir + os.pathsep + os.environ["PATH"],
            "HA_ROLLOUT_HOSTS": json.dumps(HOSTS),
            "HA_ROLLOUT_DEPLOY": self.deploy_bin,
            "HA_ROLLOUT_CURL": self.curl_bin,
            "HA_ROLLOUT_POLL": "0.05",
        }
        if use_wrapper:
            cmd = [fleet_deploy, "--pair", *args]
        else:
            cmd = [sys.executable, script, *args]
        return subprocess.run(cmd, env=env, capture_output=True, text=True)


def make_state(master="elitedesk", backup="router", **extra):
    return {
        "hosts": {
            master: {
                "target": HOSTS[master]["target"],
                "role": "master",
                "generation": GEN_OLD,
                "handover_pinned": False,
            },
            backup: {
                "target": HOSTS[backup]["target"],
                "role": "backup",
                "generation": GEN_OLD,
                "handover_pinned": False,
            },
        },
        "pair_reasons": [],
        **extra,
    }


class HaRolloutTests(unittest.TestCase):
    def test_full_standby_first_rollout_and_mixed_generation_window(self):
        h = FakePairHarness(make_state(master="elitedesk", backup="router"))
        done = h.run("--hold-minutes", "10", "--readiness-timeout", "2")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("mixed-generation window", done.stdout)

        events = h.events()
        # BACKUP (router) must be deployed before handover, and MASTER (elitedesk) only after probes.
        idx_deploy_backup = events.index("deploy router")
        idx_handover = next(i for i, e in enumerate(events) if "ha handover --hold-minutes" in e)
        idx_probe_v4 = events.index("probe v4")
        idx_probe_v6 = events.index("probe v6")
        idx_deploy_master = events.index("deploy elitedesk")
        idx_cancel = next(i for i, e in enumerate(events) if "ha handover --cancel" in e)

        self.assertLess(idx_deploy_backup, idx_handover)
        self.assertLess(idx_handover, idx_probe_v4)
        self.assertLess(idx_probe_v4, idx_probe_v6)
        self.assertLess(idx_probe_v6, idx_deploy_master)
        self.assertLess(idx_deploy_master, idx_cancel)

        final = h.load_state()
        self.assertEqual(final["hosts"]["router"]["generation"], GEN_NEW)
        self.assertEqual(final["hosts"]["elitedesk"]["generation"], GEN_NEW)
        self.assertFalse(final["hosts"]["elitedesk"]["handover_pinned"])

    def test_runtime_role_discovery_flipped_roles(self):
        # router is currently MASTER, elitedesk is BACKUP: elitedesk must deploy first!
        h = FakePairHarness(make_state(master="router", backup="elitedesk"))
        done = h.run("--readiness-timeout", "2")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        deploys = [e for e in h.events() if e.startswith("deploy ")]
        self.assertEqual(deploys, ["deploy elitedesk", "deploy router"])

    def test_broken_backup_deploy_stops_without_touching_master(self):
        h = FakePairHarness(make_state(fail_deploy=["router"]))
        done = h.run("--readiness-timeout", "2")
        self.assertEqual(done.returncode, 1)
        self.assertIn("MASTER (elitedesk) was NOT touched", done.stderr)
        self.assertEqual([e for e in h.events() if e.startswith("deploy ")], ["deploy router"])
        self.assertFalse(any("handover" in e for e in h.events()))
        final = h.load_state()
        self.assertEqual(final["hosts"]["elitedesk"]["generation"], GEN_OLD)
        self.assertEqual(final["hosts"]["elitedesk"]["role"], "master")

    def test_broken_backup_readiness_gate_stops_without_handover_or_touching_master(self):
        # BACKUP switches to a broken generation that breaks conntrackd/Kea sync.
        h = FakePairHarness(
            make_state(post_deploy_pair_reasons={"router": ["conntrack_stale", "kea_partner_down"]})
        )
        done = h.run("--readiness-timeout", "1")
        self.assertEqual(done.returncode, 1)
        self.assertIn("conntrack_stale", done.stderr)
        self.assertIn("MASTER (elitedesk) was NOT handed over", done.stderr)
        self.assertEqual([e for e in h.events() if e.startswith("deploy ")], ["deploy router"])
        self.assertFalse(any("handover" in e for e in h.events()))
        final = h.load_state()
        self.assertEqual(final["hosts"]["elitedesk"]["generation"], GEN_OLD)
        self.assertEqual(final["hosts"]["elitedesk"]["role"], "master")

    def test_forwarding_probe_failure_restores_known_good_master_even_when_flipped(self):
        # Flipped roles: router (lower priority) was MASTER, elitedesk (higher priority) was BACKUP.
        # Cancelling router's hold alone wouldn't preempt elitedesk; ha-rollout must also hand back from elitedesk.
        h = FakePairHarness(make_state(master="router", backup="elitedesk", fail_probes=["v6"]))
        done = h.run("--readiness-timeout", "2")
        self.assertEqual(done.returncode, 1)
        self.assertIn("IPv6 forwarding probe failed", done.stderr)
        self.assertIn("Restored MASTER to known-good node (router)", done.stderr)
        self.assertEqual([e for e in h.events() if e.startswith("deploy ")], ["deploy elitedesk"])
        self.assertTrue(any("ssh router sudo routerctl ha handover --cancel" in e for e in h.events()))
        self.assertTrue(any("ssh elitedesk sudo routerctl ha handover --hold-minutes" in e for e in h.events()))
        final = h.load_state()
        self.assertEqual(final["hosts"]["router"]["generation"], GEN_OLD)
        self.assertEqual(final["hosts"]["router"]["role"], "master")
        self.assertEqual(final["hosts"]["elitedesk"]["role"], "backup")
        self.assertTrue(final["hosts"]["elitedesk"]["handover_pinned"])

    def test_refuses_second_deploy_if_hold_expired_and_former_master_preempted(self):
        st = make_state(master="elitedesk", backup="router")
        h = FakePairHarness(st)
        # Simulate hold having already expired before Step 6 by setting handover_until in the past.
        # Patch fake ssh to return handover_until = 1 on elitedesk when pinned.
        with open(os.path.join(h.bin_dir, "ssh"), encoding="utf-8") as f:
            ssh_code = f.read()
        ssh_code = ssh_code.replace(
            '"handover_pinned": h.get("handover_pinned", False),',
            '"handover_pinned": h.get("handover_pinned", False), "handover_until": 1 if h.get("handover_pinned") else None,',
        )
        write_executable(os.path.join(h.bin_dir, "ssh"), ssh_code)
        done = h.run("--readiness-timeout", "2")
        self.assertEqual(done.returncode, 1)
        self.assertIn("<60s remaining", done.stderr)
        self.assertEqual([e for e in h.events() if e.startswith("deploy ")], ["deploy router"])

    def test_former_master_deploy_failure_keeps_handover_hold(self):
        h = FakePairHarness(make_state(fail_deploy=["elitedesk"]))
        done = h.run("--readiness-timeout", "2")
        self.assertEqual(done.returncode, 1)
        self.assertIn("handover hold left in place on elitedesk", done.stderr)
        self.assertFalse(any("ha handover --cancel" in e for e in h.events()))
        final = h.load_state()
        self.assertEqual(final["hosts"]["router"]["role"], "master")
        self.assertTrue(final["hosts"]["elitedesk"]["handover_pinned"])

    def test_no_handback_leaves_hold_in_place(self):
        h = FakePairHarness(make_state())
        done = h.run("--no-handback", "--readiness-timeout", "2")
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("--no-handback", done.stdout)
        self.assertIn("--cancel --json", done.stdout)
        self.assertFalse(any("ha handover --cancel" in e for e in h.events()))
        self.assertTrue(h.load_state()["hosts"]["elitedesk"]["handover_pinned"])

    def test_split_brain_refuses_to_run(self):
        st = make_state()
        st["hosts"]["router"]["role"] = "master"
        h = FakePairHarness(st)
        done = h.run()
        self.assertEqual(done.returncode, 1)
        self.assertIn("exactly one master and one backup", done.stderr)
        self.assertEqual([e for e in h.events() if e.startswith("deploy ")], [])

    def test_fleet_deploy_wrapper_pair_rejects_lone_member(self):
        # WHY: the wrapper injects the inventory's VRRP members over HA_ROLLOUT_HOSTS,
        # and elitedesk is the only one since router retired (docs/router-vrrp.md#retiring-router).
        # The synthetic-pair tests above drive ha-rollout directly. When a second
        # member joins, flip this back to a dry run that expects the plan.
        h = FakePairHarness(make_state(master="elitedesk", backup="router"))
        done = h.run("--dry-run", use_wrapper=True)
        self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
        self.assertIn("expected exactly 2 VRRP members, found 1: ['elitedesk']", done.stderr)
        self.assertNotIn("Dry-run plan", done.stdout)
        self.assertEqual(h.events(), [])

if __name__ == "__main__":
    unittest.main()
