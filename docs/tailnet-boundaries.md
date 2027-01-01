# Tailnet boundaries for Rex and t3code

Both give a shell, or an agent that has one, as `deepwatrcreatur` on `phoenix`
and `emerald`.

| Service | Way in | Who |
| --- | --- | --- |
| Rex | Tailscale Serve, `:7297` | The operator's own Tailscale login only. Tagged devices and other users are refused. |
| t3code | Tailscale Serve, `:443` | Any device the tailnet policy lets reach the host, plus t3code's own pairing. TCP 3773 is closed on the LAN. |

[Decision 0009](decisions/0009-netbird-overlay-and-rex-tls.md) plans to move
both behind Caddy and NetBird.

## The Tailscale operator

`t3 serve --tailscale-serve` runs as the user, so that user is made the
Tailscale operator (`--operator`). The cost is that every process running as the
user, coding agents included, can change Tailscale on that host without `sudo`:
serve another local port to the tailnet, or turn Tailscale off. These accounts
already have passwordless `sudo`, so removing the operator alone would gain
nothing. Agents that must not have this power need an account or VM of their own
(`nch-sny.117`).

Tailscale Funnel would publish a port to the internet. It needs a `funnel` node
attribute in the tailnet policy. On 2027-01-01 `phoenix` did not have it:

```sh
tailscale status --json | jq '.Self.CapMap | keys | map(select(test("funnel")))'
```

An empty list means the policy does not allow Funnel on that host.

## Steps only the operator can take

These are in the Tailscale admin console and can lock devices out, so do them
with console access to `elitedesk`:

1. **Keep Funnel off.** Leave `funnel` out of `nodeAttrs` in the policy.
2. **Tailnet Lock.** Off on 2027-01-01. Turn it on with at least two signing
   devices and keep the disablement secrets in Bitwarden. Afterwards a signing
   device must approve every new device.
3. **Grants.** Replace the allow-all rule so phones and workstations reach only
   the ports they use, and only workstations reach the router, NAS, Proxmox and
   CI admin pages. Use the console's preview before saving.
