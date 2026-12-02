import runpy
import sys
import unittest

script = sys.argv.pop(1)
closure_diff_script = sys.argv.pop(1)
mod = runpy.run_path(script)
closure_diff = mod["load_closure_diff"](closure_diff_script)
HostBuild = mod["HostBuild"]


def store_path(name, digest="a"):
    return f"/nix/store/{digest * 32}-{name}"


class FlakeUpdateDiffTests(unittest.TestCase):
    def test_unchanged_host(self):
        kernel = store_path("linux-6.18.16")
        build = HostBuild(toplevel=store_path("sys"), kernel=kernel, closure={kernel, store_path("hello-1.0")})
        res = mod["diff_host"]("router", build, build, closure_diff)
        self.assertEqual(res.status, "unchanged")
        self.assertEqual(res.reboot, "no")
        self.assertEqual(res.store_paths, "2 -> 2")

    def test_changed_host_with_reboot(self):
        old_k, new_k = store_path("linux-6.18.16"), store_path("linux-6.18.17", "b")
        initrd = store_path("initrd-linux-6.18.16")
        old_b = HostBuild(store_path("sys-1"), old_k, {old_k, store_path("curl-8.10.0")}, initrd)
        new_b = HostBuild(store_path("sys-2", "b"), new_k, {new_k, store_path("curl-8.11.0", "b")}, initrd)
        res = mod["diff_host"]("elitedesk", old_b, new_b, closure_diff)
        self.assertEqual(res.status, "changed")
        self.assertEqual(res.reboot, "yes")
        self.assertIn("  curl: 8.10.0 -> 8.11.0", res.lines)
        self.assertTrue(any("reboot is needed" in line for line in res.lines))

    def test_initrd_only_change_needs_reboot(self):
        kernel = store_path("linux-6.18.16")
        old_i, new_i = store_path("initrd-linux-6.18.16"), store_path("initrd-linux-6.18.16", "b")
        old_b = HostBuild(store_path("sys-1"), kernel, {kernel, old_i}, old_i)
        new_b = HostBuild(store_path("sys-2", "b"), kernel, {kernel, new_i}, new_i)
        res = mod["diff_host"]("router", old_b, new_b, closure_diff)
        self.assertEqual(res.status, "changed")
        self.assertEqual(res.reboot, "yes")
        self.assertTrue(any("Initrd differs" in line for line in res.lines))

    def test_truncates_long_diff(self):
        k = store_path("linux-6.18.16")
        old_c = {k} | {store_path(f"pkg{i:03d}-1.0") for i in range(30)}
        new_c = {k} | {store_path(f"pkg{i:03d}-2.0", "b") for i in range(30)}
        res = mod["diff_host"]("lattitude", HostBuild("a", k, old_c), HostBuild("b", k, new_c), closure_diff, max_lines=10)
        self.assertEqual(len(res.lines), 11)
        self.assertIn("omitted", res.lines[-1])

    def test_failed_host_and_markdown(self):
        fail = mod["failed_host"]("clan-spike", "HEAD", "line1\nerror: eval failed\n")
        self.assertEqual(fail.status, "build failed")
        self.assertEqual(fail.reboot, "—")
        md = mod["render_markdown"]([fail], "origin/main", "HEAD")
        self.assertIn("| `clan-spike` | build failed | — | — |", md)
        self.assertIn("error: eval failed", md)
        self.assertIn(mod["MARKER_START"], md)
        self.assertIn(mod["MARKER_END"], md)

    def test_merge_pr_body_preserves_bead_and_is_idempotent(self):
        base_body = "Weekly update.\n\nBead: none (scheduled weekly flake.lock update)\n"
        sec1 = f"{mod['MARKER_START']}\nfirst\n{mod['MARKER_END']}"
        sec2 = f"{mod['MARKER_START']}\nsecond\n{mod['MARKER_END']}"
        merged1 = mod["merge_pr_body"](base_body, sec1)
        self.assertIn("Bead: none (scheduled weekly flake.lock update)", merged1)
        self.assertIn("first", merged1)
        merged2 = mod["merge_pr_body"](merged1, sec2)
        self.assertIn("Bead: none (scheduled weekly flake.lock update)", merged2)
        self.assertNotIn("first", merged2)
        self.assertIn("second", merged2)
        self.assertEqual(merged2.count(mod["MARKER_START"]), 1)

    def test_load_combined_diffs_and_missing_expected_host(self):
        import dataclasses, json, tempfile
        from pathlib import Path

        k = store_path("linux-6.18.16")
        b = HostBuild(store_path("sys"), k, {k}, store_path("initrd"))
        router_diff = mod["diff_host"]("router", b, b, closure_diff)
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "diff-router.json").write_text(
                json.dumps([dataclasses.asdict(router_diff)]),
                encoding="utf-8",
            )
            combined = mod["load_combined_diffs"](tmp, expected_hosts=["elitedesk", "router"])
            self.assertEqual([d.host for d in combined], ["elitedesk", "router"])
            self.assertEqual(combined[0].status, "build failed")
            self.assertIn("timed out", combined[0].lines[0])
            self.assertEqual(combined[1].status, "unchanged")

    def test_collect_eval_closure_walks_assembly_drvs_both_schemas(self):
        sys_drv = store_path("nixos-system-emerald-26.05.drv", "a")
        sys_out = store_path("nixos-system-emerald-26.05", "1")
        path_drv = store_path("system-path.drv", "b")
        path_out = store_path("system-path", "2")
        bind_drv = store_path("bind-9.20.31.drv", "c")
        bind_bin = store_path("bind-9.20.31-dnsutils", "3")
        bind_dev = store_path("bind-9.20.31-dev", "4")
        gcc_drv = store_path("gcc-14.2.0.drv", "d")
        gcc_out = store_path("gcc-14.2.0", "5")

        # Newer nix derivation show schema (nested derivations + inputs.drvs + relative names)
        new_graph = {
            sys_drv: {
                "outputs": {"out": {"path": sys_out.removeprefix("/nix/store/")}},
                "inputs": {"drvs": {path_drv.removeprefix("/nix/store/"): {"outputs": ["out"]}}},
            },
            path_drv: {
                "outputs": {"out": {"path": path_out.removeprefix("/nix/store/")}},
                "inputs": {"drvs": {bind_drv.removeprefix("/nix/store/"): {"outputs": ["dnsutils"]}}},
            },
            # bind_drv's selected output is resolved, but its inputDrvs (gcc_drv) are NOT walked
            bind_drv: {
                "outputs": {
                    "dnsutils": {"path": bind_bin.removeprefix("/nix/store/")},
                    "dev": {"path": bind_dev.removeprefix("/nix/store/")},
                },
                "inputs": {"drvs": {gcc_drv.removeprefix("/nix/store/"): {"outputs": ["out"]}}},
            },
            gcc_drv: {
                "outputs": {"out": {"path": gcc_out.removeprefix("/nix/store/")}},
                "inputs": {"drvs": {}},
            },
        }
        seen_batches = []

        def show_new(batch):
            seen_batches.append(list(batch))
            return {
                "version": 4,
                "derivations": {k.removeprefix("/nix/store/"): new_graph[k] for k in batch},
            }

        res_new = mod["collect_eval_closure"](sys_drv, show_new)
        self.assertIn(bind_bin, res_new)
        self.assertNotIn(bind_dev, res_new)
        self.assertNotIn(bind_drv.removesuffix(".drv"), res_new)
        self.assertNotIn(gcc_out, res_new)
        self.assertNotIn(gcc_drv, [d for b in seen_batches for d in b])

        # Legacy nix derivation show schema (top-level map + inputDrvs)
        old_graph = {
            sys_drv: {
                "outputs": {"out": {"path": sys_out}},
                "inputDrvs": {path_drv: ["out"]},
            },
            path_drv: {
                "outputs": {"out": {"path": path_out}},
                "inputDrvs": {bind_drv: ["dnsutils"]},
            },
            bind_drv: {
                "outputs": {"dnsutils": {"path": bind_bin}, "dev": {"path": bind_dev}},
                "inputDrvs": {gcc_drv: ["out"]},
            },
        }
        res_old = mod["collect_eval_closure"](sys_drv, lambda batch: {k: old_graph[k] for k in batch})
        self.assertEqual(res_old, res_new)

    def test_container_host_without_kernel_or_initrd(self):
        import json
        from unittest import mock

        sys_drv = store_path("nixos-system-authentik-host-26.05.drv", "a")
        sys_out = store_path("nixos-system-authentik-host-26.05", "1")
        curl_drv = store_path("curl-8.10.0.drv", "b")
        curl_out = store_path("curl-8.10.0", "2")
        eval_calls = []

        def fake_run(cmd, **kwargs):
            if cmd[:2] == ["nix", "eval"]:
                eval_calls.append(cmd)
                payload = {
                    "toplevel": sys_out,
                    "drvPath": sys_drv,
                    "kernel": "",
                    "initrd": "",
                }
                return mock.Mock(returncode=0, stdout=json.dumps(payload), stderr="")
            if cmd[:3] == ["nix", "derivation", "show"]:
                graph = {
                    sys_drv: {
                        "outputs": {"out": {"path": sys_out}},
                        "inputDrvs": {curl_drv: ["out"]},
                    },
                    curl_drv: {
                        "outputs": {"out": {"path": curl_out}},
                        "inputDrvs": {},
                    },
                }
                return mock.Mock(
                    returncode=0,
                    stdout=json.dumps({k: graph[k] for k in cmd[3:]}),
                    stderr="",
                )
            raise AssertionError(f"Unexpected command: {cmd}")

        with mock.patch.object(mod["subprocess"], "run", side_effect=fake_run):
            old_b = mod["eval_host"]("/tmp/flake", "authentik-host")

        self.assertEqual(len(eval_calls), 1)
        apply_expr = eval_calls[0][eval_calls[0].index("--apply") + 1]
        self.assertIn("b ? kernel", apply_expr)
        self.assertIn("b ? initialRamdisk", apply_expr)
        self.assertEqual(old_b.kernel, "")
        self.assertEqual(old_b.initrd, "")
        self.assertNotIn("", old_b.closure)
        self.assertIn(curl_out, old_b.closure)

        new_b = HostBuild(store_path("sys-2", "c"), "", {sys_out, store_path("curl-8.11.0", "3")}, "")
        res = mod["diff_host"]("authentik-host", old_b, new_b, closure_diff)
        self.assertEqual(res.status, "changed")
        self.assertEqual(res.reboot, "no")
        self.assertIn("  curl: 8.10.0 -> 8.11.0", res.lines)


unittest.main()
