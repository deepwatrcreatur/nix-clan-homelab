"""Build migrated NixOS hosts across two git refs and render per-host closure diffs.

Usage:
  flake-update-diff.py [--base REF] [--head REF] [--hosts H1,H2] [--out PATH] [--json-out PATH] [--update-pr NUM]
  flake-update-diff.py --list-hosts
  flake-update-diff.py --combine DIR [--expected-hosts JSON] [--base REF] [--head REF] [--update-pr NUM]

Compares every migrated NixOS host from inventory/hosts.nix (no SSH) using
scripts/closure-diff.py and emits a Markdown summary suitable for a PR body.
"""

import argparse
import dataclasses
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

MARKER_START = "<!-- flake-update-diff-start -->"
MARKER_END = "<!-- flake-update-diff-end -->"
MAX_DETAIL_LINES = 150
ASSEMBLY_DRV_RE = re.compile(
    r"-(nixos-system-|system-path|etc|system-units|user-units|unit-|home-manager-generation|home-manager-path|home-manager-files|user-environment|activate|X-Restart-Triggers)"
)
DRV_SHOW_BATCH_SIZE = 200


def load_closure_diff(script_path=None):
    path = Path(script_path) if script_path else Path(__file__).with_name("closure-diff.py")
    spec = importlib.util.spec_from_file_location("closure_diff", path)
    if spec is None or spec.loader is None:
        raise ImportError(f"Could not load closure_diff from {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@dataclasses.dataclass
class HostBuild:
    toplevel: str
    kernel: str
    closure: set[str]
    initrd: str = ""


@dataclasses.dataclass
class HostDiff:
    host: str
    status: str  # "unchanged", "changed", "build failed"
    store_paths: str
    reboot: str  # "yes", "no", "—"
    lines: list[str]


def diff_host(host, old_build, new_build, closure_diff, max_lines=MAX_DETAIL_LINES):
    lines = closure_diff.report(old_build.closure, new_build.closure)
    reboot_lines = list(closure_diff.reboot_notice(old_build.kernel, new_build.kernel))
    if old_build.initrd != new_build.initrd:
        reboot_lines.append("Initrd differs from the base build: a reboot is needed to run it.")
    lines = lines + reboot_lines
    unchanged = (
        old_build.closure == new_build.closure
        and old_build.kernel == new_build.kernel
        and old_build.initrd == new_build.initrd
    )
    status = "unchanged" if unchanged else "changed"
    reboot = "yes" if reboot_lines else "no"
    store_paths = f"{len(old_build.closure)} -> {len(new_build.closure)}"
    if len(lines) > max_lines:
        omitted = len(lines) - max_lines
        lines = lines[:max_lines] + [f"... ({omitted} more lines omitted)"]
    return HostDiff(
        host=host,
        status=status,
        store_paths=store_paths,
        reboot=reboot,
        lines=lines,
    )


def failed_host(host, stage, stderr_text, max_lines=40):
    tail = [line for line in (stderr_text or "").splitlines() if line.strip()][-max_lines:]
    lines = [f"Build failed on {stage}:"] + (tail or ["(no stderr output)"])
    return HostDiff(
        host=host,
        status="build failed",
        store_paths="—",
        reboot="—",
        lines=lines,
    )


def load_combined_diffs(combine_dir, expected_hosts=None):
    by_host = {}
    root = Path(combine_dir)
    if root.exists():
        for path in sorted(root.rglob("*.json")):
            entries = json.loads(path.read_text(encoding="utf-8"))
            for item in entries:
                diff = HostDiff(
                    host=item["host"],
                    status=item["status"],
                    store_paths=item["store_paths"],
                    reboot=item["reboot"],
                    lines=list(item["lines"]),
                )
                by_host[diff.host] = diff
    for host in expected_hosts or []:
        if host not in by_host:
            by_host[host] = HostDiff(
                host=host,
                status="build failed",
                store_paths="—",
                reboot="—",
                lines=["Matrix job timed out or failed before producing a diff artifact."],
            )
    return [by_host[name] for name in sorted(by_host)]


def render_markdown(host_diffs, base_ref, head_ref):
    out = [
        MARKER_START,
        "## Per-host closure diffs",
        "",
        f"Compared `{base_ref}` -> `{head_ref}` across migrated NixOS hosts (no SSH; routers stay manual deploys).",
        "",
        "| Host | Status | Store paths | Reboot needed |",
        "| --- | --- | --- | --- |",
    ]
    for item in host_diffs:
        out.append(f"| `{item.host}` | {item.status} | {item.store_paths} | {item.reboot} |")
    out.append("")
    for item in host_diffs:
        summary = f"<code>{item.host}</code> — {item.status}"
        if item.reboot == "yes":
            summary += " (reboot needed)"
        out.extend(
            [
                "<details>",
                f"<summary>{summary}</summary>",
                "",
                "```text",
                *item.lines,
                "```",
                "",
                "</details>",
                "",
            ]
        )
    out.append(MARKER_END)
    return "\n".join(out)


def merge_pr_body(existing_body, section):
    body = existing_body or ""
    pattern = re.compile(
        re.escape(MARKER_START) + r".*?" + re.escape(MARKER_END),
        re.DOTALL,
    )
    if pattern.search(body):
        return pattern.sub(lambda _m: section, body, count=1)
    if body.strip():
        return body.rstrip() + "\n\n" + section + "\n"
    return section + "\n"


def discover_migrated_hosts(repo_dir):
    expr = (
        'hosts: builtins.sort (a: b: a < b) '
        '(builtins.filter (n: (hosts.${n}.migrated or false) && (hosts.${n}.kind or "") == "nixos") '
        '(builtins.attrNames hosts))'
    )
    proc = subprocess.run(
        [
            "nix",
            "eval",
            "--json",
            "--file",
            str(Path(repo_dir) / "inventory" / "hosts.nix"),
            "--apply",
            expr,
        ],
        check=True,
        capture_output=True,
        text=True,
    )
    return json.loads(proc.stdout)


def _norm_store_path(path):
    return path if path.startswith("/nix/store/") else f"/nix/store/{path}"


def _selected_outputs(dep_value):
    if isinstance(dep_value, list):
        return dep_value
    if isinstance(dep_value, dict):
        return dep_value.get("outputs") or []
    return []


def collect_eval_closure(toplevel_drv, show_drvs_fn):
    """Walk NixOS assembly derivations and resolve selected leaf outputs without building."""
    visited = set()
    queue = [_norm_store_path(toplevel_drv)]
    collected = set()
    leaf_outputs: dict[str, set[str]] = {}

    while queue:
        pending = [d for d in queue if d not in visited]
        queue = []
        if not pending:
            break
        for i in range(0, len(pending), DRV_SHOW_BATCH_SIZE):
            batch = pending[i : i + DRV_SHOW_BATCH_SIZE]
            visited.update(batch)
            parsed = show_drvs_fn(batch)
            drvs_map = parsed.get("derivations", parsed)
            for info in drvs_map.values():
                for out_info in info.get("outputs", {}).values():
                    if out_info.get("path"):
                        collected.add(_norm_store_path(out_info["path"]))
                dep_map = info.get("inputDrvs") or info.get("inputs", {}).get("drvs", {})
                for dep, dep_val in dep_map.items():
                    dep_path = _norm_store_path(dep)
                    if ASSEMBLY_DRV_RE.search(dep_path):
                        if dep_path not in visited:
                            queue.append(dep_path)
                    else:
                        leaf_outputs.setdefault(dep_path, set()).update(_selected_outputs(dep_val))

    leaf_list = sorted(leaf_outputs)
    for i in range(0, len(leaf_list), DRV_SHOW_BATCH_SIZE):
        batch = leaf_list[i : i + DRV_SHOW_BATCH_SIZE]
        parsed = show_drvs_fn(batch)
        drvs_map = parsed.get("derivations", parsed)
        for dep_key, info in drvs_map.items():
            dep_path = _norm_store_path(dep_key)
            wanted = leaf_outputs.get(dep_path) or set()
            outputs = info.get("outputs", {})
            for out_name in (wanted or outputs.keys()):
                out_info = outputs.get(out_name)
                if out_info and out_info.get("path"):
                    collected.add(_norm_store_path(out_info["path"]))
    return collected


def _nix_derivation_show(drv_paths):
    proc = subprocess.run(
        ["nix", "derivation", "show", *drv_paths],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr or proc.stdout)
    return json.loads(proc.stdout)


def eval_host(flake_dir, host):
    """Evaluate a host's toplevel, kernel, initrd, and runtime assembly paths without realizing derivations."""
    target = f"{flake_dir}#nixosConfigurations.{host}.config.system.build"
    # WHY: LXC container hosts (boot.isContainer = true) do not define kernel or initialRamdisk.
    expr = (
        'b: { toplevel = b.toplevel.outPath; drvPath = b.toplevel.drvPath; '
        'kernel = if b ? kernel then b.kernel.outPath else ""; '
        'initrd = if b ? initialRamdisk then b.initialRamdisk.outPath else ""; }'
    )
    proc = subprocess.run(
        ["nix", "eval", "--json", target, "--apply", expr],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr or proc.stdout)
    data = json.loads(proc.stdout)
    closure = collect_eval_closure(data["drvPath"], _nix_derivation_show)
    if data["kernel"]:
        closure.add(data["kernel"])
    if data["initrd"]:
        closure.add(data["initrd"])
    return HostBuild(
        toplevel=data["toplevel"],
        kernel=data["kernel"],
        closure=closure,
        initrd=data["initrd"],
    )


def build_host(flake_dir, host):
    target = f"{flake_dir}#nixosConfigurations.{host}.config.system.build.toplevel"
    proc = subprocess.run(
        ["nix", "build", "--no-link", "--print-out-paths", target],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr or proc.stdout)
    toplevel = proc.stdout.strip().splitlines()[-1]
    kernel = os.path.realpath(os.path.join(toplevel, "kernel"))
    initrd = os.path.realpath(os.path.join(toplevel, "initrd"))
    q = subprocess.run(
        ["nix-store", "-qR", toplevel],
        check=True,
        capture_output=True,
        text=True,
    )
    closure = {line.strip() for line in q.stdout.splitlines() if line.strip()}
    return HostBuild(toplevel=toplevel, kernel=kernel, closure=closure, initrd=initrd)


def checkout_worktree(repo_dir, ref, dest_dir):
    subprocess.run(
        ["git", "-C", str(repo_dir), "worktree", "add", "--detach", str(dest_dir), ref],
        check=True,
        capture_output=True,
        text=True,
    )


def remove_worktree(repo_dir, dest_dir):
    subprocess.run(
        ["git", "-C", str(repo_dir), "worktree", "remove", "--force", str(dest_dir)],
        check=False,
        capture_output=True,
        text=True,
    )


def update_pr_body(pr_number, section):
    view = subprocess.run(
        ["gh", "pr", "view", str(pr_number), "--json", "body", "--jq", ".body"],
        check=True,
        capture_output=True,
        text=True,
    )
    merged = merge_pr_body(view.stdout, section)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", delete=False) as handle:
        handle.write(merged)
        body_file = handle.name
    try:
        subprocess.run(
            ["gh", "pr", "edit", str(pr_number), "--body-file", body_file],
            check=True,
        )
    finally:
        os.unlink(body_file)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=".", help="Path to git repository")
    parser.add_argument("--base", default="origin/main", help="Base git ref")
    parser.add_argument("--head", default="HEAD", help="Head git ref")
    parser.add_argument("--hosts", default="", help="Comma-separated host override")
    parser.add_argument("--list-hosts", action="store_true", help="Print migrated NixOS hosts as JSON and exit")
    parser.add_argument("--combine", default="", help="Combine per-host JSON files from directory")
    parser.add_argument("--expected-hosts", default="", help="JSON array of expected hosts when using --combine")
    parser.add_argument("--out", default="", help="Write Markdown report to file")
    parser.add_argument("--json-out", default="", help="Write per-host diff results as JSON")
    parser.add_argument("--update-pr", default="", help="Update PR body via gh pr edit")
    parser.add_argument("--allow-build-failure", action="store_true", help="Exit 0 even when a host build fails")
    parser.add_argument(
        "--eval-only",
        action="store_true",
        help="Evaluate derivations and assembly inputs instead of realizing full closures",
    )
    args = parser.parse_args(argv)

    repo_dir = Path(args.repo).resolve()

    if args.list_hosts:
        print(json.dumps(discover_migrated_hosts(repo_dir)))
        return 0

    if args.combine:
        expected = json.loads(args.expected_hosts) if args.expected_hosts else []
        host_diffs = load_combined_diffs(args.combine, expected_hosts=expected)
        any_failed = any(d.status == "build failed" for d in host_diffs)
    else:
        closure_diff = load_closure_diff()
        hosts = [h.strip() for h in args.hosts.split(",") if h.strip()] or discover_migrated_hosts(repo_dir)
        host_diffs = []
        any_failed = False

        with tempfile.TemporaryDirectory(prefix="flake-update-diff-") as tmp:
            base_dir = Path(tmp) / "base"
            head_dir = Path(tmp) / "head"
            checkout_worktree(repo_dir, args.base, base_dir)
            checkout_worktree(repo_dir, args.head, head_dir)
            try:
                inspect_host = eval_host if args.eval_only else build_host
                verb = "Evaluating" if args.eval_only else "Building"
                for host in hosts:
                    print(f"[{host}] {verb} {args.base}...", file=sys.stderr, flush=True)
                    try:
                        old_build = inspect_host(base_dir, host)
                    except RuntimeError as exc:
                        any_failed = True
                        host_diffs.append(failed_host(host, args.base, str(exc)))
                        print(f"[{host}] {verb} failed on {args.base}", file=sys.stderr, flush=True)
                        continue
                    print(f"[{host}] {verb} {args.head}...", file=sys.stderr, flush=True)
                    try:
                        new_build = inspect_host(head_dir, host)
                    except RuntimeError as exc:
                        any_failed = True
                        host_diffs.append(failed_host(host, args.head, str(exc)))
                        print(f"[{host}] {verb} failed on {args.head}", file=sys.stderr, flush=True)
                        continue
                    diff = diff_host(host, old_build, new_build, closure_diff)
                    host_diffs.append(diff)
                    print(
                        f"[{host}] {diff.status} ({diff.store_paths}, reboot={diff.reboot})",
                        file=sys.stderr,
                        flush=True,
                    )
            finally:
                remove_worktree(repo_dir, base_dir)
                remove_worktree(repo_dir, head_dir)

    if args.json_out:
        Path(args.json_out).write_text(
            json.dumps([dataclasses.asdict(d) for d in host_diffs], indent=2) + "\n",
            encoding="utf-8",
        )

    markdown = render_markdown(host_diffs, args.base, args.head)
    if args.out:
        Path(args.out).write_text(markdown + "\n", encoding="utf-8")
    elif not args.json_out:
        print(markdown)

    if args.update_pr:
        update_pr_body(args.update_pr, markdown)

    if any_failed and not args.allow_build_failure:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
