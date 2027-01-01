# Loopyard

[Loopyard](https://github.com/loopyard/loopyard) runs coding agents on several
machines from one web page. One machine runs the **server**; every other
machine runs a **runner** that connects to it. Nothing elects a new server:
while it is down, agents keep working but cannot be managed.

| Host | Role | Declared in |
|---|---|---|
| emerald | server, plus its own runner | `modules/aspects/loopyard-server.nix` |
| pyrite | runner (program installed; joined by hand, below) | `modules/_darwin/hosts/pyrite.nix` |

Upstream publishes Apple silicon builds only, so
`modules/_packages/loopyard.nix` builds it from source, pinned to a commit. It
is an early development version: accounts, machines and conversations live in
`~/.loopyard2` on emerald and are not backed up.

## Security

Anyone signed in to Loopyard can run commands as `deepwatrcreatur` on every
joined machine; agents are not sandboxed. So:

- Ports 4040-4043 are open on `tailscale0` only. The LAN is closed.
- A new server lets nobody in until its one-time setup link is used. That link
  is printed on emerald (and in its user journal), and works for an hour.
- Do not put Tailscale Serve or Caddy on loopback in front of it. Loopyard
  trusts a loopback request that names `localhost`, and a proxy can pass one on.

## First use

1. On emerald, print the setup link and open it from a device on the tailnet.
   The certificate is Loopyard's own, so the browser warns once:
   ```sh
   loopyard server link
   ```
2. Add Claude and Codex accounts on the Accounts page.

## Adding pyrite

emerald cannot build the Mac program, so give it a copy of pyrite's. After
deploying pyrite, on emerald:

```sh
mkdir -p ~/.loopyard2/downloads
scp pyrite:/etc/profiles/per-user/deepwatrcreatur/bin/loopyard \
  ~/.loopyard2/downloads/loopyard-macos-x86_64
```

Then open Machines, Add a machine, run the line it shows on pyrite, and press
Allow. It installs `~/.local/bin/loopyard` and starts it at login. Undo it on
pyrite with `loopyard runner uninstall`.

GOTCHA: that copy still uses libraries from pyrite's Nix store, which the
declared package keeps from being garbage collected. After changing the pinned
commit, deploy pyrite first, then repeat the copy, then deploy emerald.

## Operating it

```sh
systemctl --user status loopyard
journalctl --user -u loopyard
systemctl --user stop loopyard     # the server only; agents keep working
loopyard server stop --agents      # ends the agents too; systemd then restarts the server
```

Joining phoenix needs a runner service for NixOS, which Loopyard does not
provide (its join line is for Macs). It is not set up yet.
