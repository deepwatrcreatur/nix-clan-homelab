# Superlogical Rex Server

`modules/aspects/rex.nix` runs the official [Superlogical Rex](https://superlogical.com)
server (`inputs.rex`, pinned to the immutable `stable` release tarball in
`flake.lock`) on `phoenix` and `emerald`.

## Architecture

Each host runs two coordinated pieces from the upstream flake modules:

1. **System login server (`services.rex.loginServer`, `rex.nixosModules.default`)**
   - Listens on the host's existing Tailscale daemon via `rex-tailscale-serve` on
     **HTTPS port `7297`** (`https://<host>.<tailnet>.ts.net:7297`).
   - Port `7297` is chosen instead of `443` because `t3code` already owns
     Tailscale Serve on `:443`. Rex clients automatically probe both `443` and
     `7297` when given a hostname.
   - Authenticates callers using Tailscale identity, opens a PAM session as
     `deepwatrcreatur`, and proxies connections to `deepwatrcreatur`'s personal
     Rex server.
2. **Personal user server (`programs.rex` & `services.rex`, `rex.homeManagerModules.default`)**
   - Installs the `rex` CLI, `xterm-rex` terminfo entries under `~/.terminfo`,
     and the SSH `TERM` guard in `~/.ssh/config`.
   - Runs `systemd --user` `rex.service` with `X-SwitchMethod = "keep-old"` so
     `fleet-deploy` does not terminate active terminal sessions.
   - Enables `users.users.deepwatrcreatur.linger = true` so the personal server
     and its sessions survive logout.

## Security Policy

`services.rex.loginServer` is currently configured with:

```nix
accounts.deepwatrcreatur.principals = [ "tailscale:*" ];
defaults."tailscale:*" = "deepwatrcreatur";
```

This grants **every authenticated person on the tailnet** shell access as
`deepwatrcreatur` on `phoenix` and `emerald`. That is appropriate only while the
tailnet is single-user/personal. **Before sharing the tailnet with anyone else,
narrow both `accounts.deepwatrcreatur.principals` and `defaults` to your
explicit Tailscale login (e.g. `tailscale:<login>`).**

## Linking Devices (macOS, iPhone, iPad, NixOS)

1. Ensure Tailscale MagicDNS and HTTPS Certificates are enabled on the tailnet.
2. Check services on each NixOS host after `fleet-deploy`:
   ```sh
   systemctl status rex-login-server rex-tailscale-serve
   systemctl --user status rex
   tailscale serve status
   ```
3. On each Mac (`pyrite`, `amethyst`), give Rex its own Tailscale node, named
   `<mac>-rex`: enable Tailscale inside `Rex.app`, or run the app's bundled CLI
   (`/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex`)
   with `server tailscale on --hostname <mac>-rex`, then open the sign-in link
   it prints.
4. Register the hosts on every server, leaving out the machine itself (a
   client that follows another server as its Home sees that server's list
   too). Each host gets two entries: its name over Tailscale, and
   `deepwatrcreatur@<host>` over SSH on the LAN, using the generated
   `~/.ssh/config`:
   ```sh
   rex hosts add emerald  https://emerald.<tailnet>.ts.net:7297
   rex hosts add phoenix  https://phoenix.<tailnet>.ts.net:7297
   rex hosts add pyrite   https://pyrite-rex.<tailnet>.ts.net
   rex hosts add amethyst https://amethyst-rex.<tailnet>.ts.net
   rex hosts add deepwatrcreatur@<host> ssh://deepwatrcreatur@<host>
   rex hosts check
   ```
5. On **iPhone** and **iPad**, join the same tailnet in
   Tailscale, open **Rex**, and point your Home server to
   `https://emerald.<tailnet>.ts.net:7297`. All registered hosts will sync
   automatically.
