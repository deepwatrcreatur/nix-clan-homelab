"""Register roundtable-mcp in each coding agent's own MCP configuration.

Usage: roundtable-mcp-register <path to roundtable-mcp>

Every client keeps other, mutable settings in the same file, so this edits one
entry in place rather than linking a file from the Nix store.
"""

import json
import os
import sys
import tempfile
from pathlib import Path

import tomlkit

NAME = "roundtable"
# A round takes minutes; the clients that limit a tool call default to about one.
TIMEOUT_S = 600


def update_json(section, entry):
    def update(text):
        config = json.loads(text) if text.strip() else {}
        servers = config.setdefault(section, {})
        # Keep what the user added to the entry, such as disabling it.
        servers[NAME] = {**servers.get(NAME, {}), **entry}
        return json.dumps(config, indent=2, ensure_ascii=False) + "\n", config

    return update, json.loads


def update_codex(command):
    def update(text):
        config = tomlkit.parse(text)
        if "mcp_servers" not in config:
            config["mcp_servers"] = tomlkit.table(is_super_table=True)
        servers = config["mcp_servers"]
        if NAME not in servers:
            servers[NAME] = tomlkit.table()
        servers[NAME]["command"] = command
        servers[NAME]["tool_timeout_sec"] = TIMEOUT_S
        return tomlkit.dumps(config), config

    return update, tomlkit.parse


def register(path, update, parse):
    # Follow links so that a config kept elsewhere is edited, not replaced.
    path = path.resolve()
    old = path.read_text() if path.exists() else ""
    new, config = update(old)
    if old.strip() and parse(old) == config:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    # WHY: clients may read the file at any moment; replace it in one step.
    # mkstemp makes it 0600, which suits files that can hold credentials.
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w") as f:
            f.write(new)
        if path.exists():
            os.chmod(tmp, path.stat().st_mode & 0o777)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def main(command):
    home = Path.home()
    clients = {
        home / ".claude.json": update_json(
            "mcpServers", {"type": "stdio", "command": command, "args": []}
        ),
        home / ".codex/config.toml": update_codex(command),
        home / ".gemini/config/mcp_config.json": update_json("mcpServers", {"command": command}),
        # opencode merges this file with a hand-written opencode.jsonc.
        home / ".config/opencode/opencode.json": update_json(
            "mcp", {"type": "local", "command": [command], "timeout": TIMEOUT_S * 1000}
        ),
    }
    for path, (update, parse) in clients.items():
        try:
            register(path, update, parse)
        except Exception as err:  # noqa: BLE001
            # One unreadable config must not fail the whole activation.
            print(f"warning: roundtable-mcp not registered in {path}: {err}", file=sys.stderr)


main(sys.argv[1])
