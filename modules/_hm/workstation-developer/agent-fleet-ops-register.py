"""Register agent-fleet-ops shared skill symlinks and AFO.md rule pointers across
Claude Code, Codex, and agy/Gemini without clobbering RTK or user rules."""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

BEGIN_MARKER = "<!-- afo-owned: BEGIN -->"
END_MARKER = "<!-- afo-owned: END -->"

AFO_BODY = """# Agent Fleet Ops (`afo`)

When spawning or coordinating coding agents (`claude`, `codex`, `agy`, `opencode`, `copilot`, `deepseek`), inspecting fleet boards, or running repeatable build/test/policy verification loops:

- Use `afo-run --backend rex|hc` (instead of raw `rex window new` or ad-hoc `tmux`) so worker panes get semantic ANSI colors and native OSC 7501/7577 status badges automatically.
- Use `afo-board` to inspect live workers alongside `beads-q` queues, and keep `beads-q` `in_progress` items matched 1:1 with active workers.
- Offload deterministic build/test/policy steps to `afo-exec-block` or `afo-wasm-worker` (zero LLM tokens, compact JSON receipts, off-context logs) instead of flooding LLM context with raw scrollback.
- Read the `agent-fleet-ops` skill (`~/.agents/skills/agent-fleet-ops/SKILL.md`) for full flags and recipes.
"""


def write_if_changed(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and not path.is_symlink():
        try:
            if path.read_text(encoding="utf-8") == text:
                return
        except OSError:
            pass
    mode = path.stat().st_mode & 0o777 if path.exists() and not path.is_symlink() else None
    tmp = path.with_name(f".{path.name}.afo-tmp")
    tmp.write_text(text, encoding="utf-8")
    if mode is not None:
        os.chmod(tmp, mode)
    tmp.replace(path)


def ensure_symlink(link: Path, target: str) -> None:
    link.parent.mkdir(parents=True, exist_ok=True)
    if link.is_symlink():
        if os.readlink(link) == target:
            return
        link.unlink()
    elif link.exists():
        # Do not clobber a non-symlink user directory or file.
        print(f"agent-fleet-ops-register: leaving existing non-symlink {link} untouched", file=sys.stderr)
        return
    link.symlink_to(target)


def ensure_include_line(path: Path, include_line: str) -> None:
    existing = path.read_text(encoding="utf-8") if path.is_file() else ""
    lines = existing.splitlines()
    if include_line in lines:
        return
    new_text = (existing.rstrip("\n") + "\n" + include_line + "\n") if existing.strip() else (include_line + "\n")
    write_if_changed(path, new_text)


def ensure_managed_block(path: Path, strip_lines: tuple[str, ...] = ()) -> None:
    block = f"{BEGIN_MARKER}\n{AFO_BODY.rstrip()}\n{END_MARKER}"
    existing = path.read_text(encoding="utf-8") if path.is_file() else ""
    if strip_lines:
        kept = [line for line in existing.splitlines() if line not in strip_lines]
        existing = ("\n".join(kept) + "\n") if kept else ""
    pattern = re.compile(rf"{re.escape(BEGIN_MARKER)}.*?{re.escape(END_MARKER)}", re.S)
    if pattern.search(existing):
        updated = pattern.sub(block, existing, count=1)
    elif "# Agent Fleet Ops (`afo`)" in existing:
        # Already present from manual setup; leave untouched rather than duplicating.
        return
    else:
        updated = (existing.rstrip("\n") + "\n\n" + block + "\n") if existing.strip() else (block + "\n")
    write_if_changed(path, updated)


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: agent-fleet-ops-register <package-store-path>", file=sys.stderr)
        return 2
    pkg = Path(argv[1])
    skill_src = pkg / "share/agent-fleet-ops/skills/agent-fleet-ops"
    if not (skill_src / "SKILL.md").is_file():
        print(f"agent-fleet-ops-register: skill not found at {skill_src}", file=sys.stderr)
        return 1

    home = Path.home()
    ensure_symlink(home / ".agents/skills/agent-fleet-ops", str(skill_src))
    for harness in (".gemini", ".claude", ".codex"):
        ensure_symlink(home / harness / "skills/agent-fleet-ops", "../../.agents/skills/agent-fleet-ops")

    claude_dir = home / ".claude"
    write_if_changed(claude_dir / "AFO.md", AFO_BODY)
    ensure_include_line(claude_dir / "CLAUDE.md", "@AFO.md")

    codex_dir = home / ".codex"
    codex_afo = codex_dir / "AFO.md"
    write_if_changed(codex_afo, AFO_BODY)
    # WHY: Codex concatenates AGENTS.md directly and does not expand @file
    # imports; embed AFO_BODY as an idempotent managed block (replacing any
    # legacy @.../AFO.md pointer line).
    ensure_managed_block(codex_dir / "AGENTS.md", strip_lines=(f"@{codex_afo}", "@AFO.md"))

    ensure_managed_block(home / ".gemini/GEMINI.md")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
