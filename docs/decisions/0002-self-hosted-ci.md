# 0002: Self-hosted CI with buildbot-nix on emerald

Status: **Accepted** (2026-11-20, user decision; bead nch-ktp.1).
Design: [`docs/self-hosted-ci.md`](../self-hosted-ci.md).

## Decision

- Run buildbot-nix directly on emerald (not an Incus or pve-rog VM). garnix
  was the starting request. Its open-sourced code (garnix-ci) is
  unmaintained upstream, a multi-service SaaS stack, and webhook-driven,
  so it was not chosen (design doc, "Why not garnix").
- Build it as a den aspect in this repo with clan vars, deployed with or
  after emerald's migration (`nch-sny.20`). Nothing is added to unified.
- Poll GitHub; no webhook route and no public exposure. The UI is for LAN
  and Tailscale clients only. Fork pull requests are never built on emerald.
- Trial emerald alongside nix-ci.com on nix-router-optimized. If it meets
  the acceptance criteria in the design doc, reduce or end the nix-ci.com
  plan.

## Consequences

- No CI on homelab hardware until emerald is migrated.
- Builds start after the polling interval (configured at 60s), not instantly.
- The router provides LAN/Tailscale-only DNS aliases (`ci` and `buildbot`) and
  a `restricted` Caddy TLS reverse proxy to `emerald:80`; no public ingress or
  webhook route is opened.
- GitHub commit statuses directly on PRs are skipped by upstream buildbot-nix
  in pure pull-based mode; build progress and logs are viewed via the internal
  Buildbot Web UI (`https://ci.deepwatercreature.com`). Enabling PR status checks
  requires inbound webhooks via the router Caddy route (`nch-ktp.5`).

## Trial results

Initiated by `nch-ktp.6` (trial window: 2026-11-30 to 2026-12-14). Onboarded 5
repositories to Buildbot master (`nix-router-optimized`, `nix-clan-homelab`,
`nix-agent-guides`, `nix-attic-infra`, `nix-ssh-keys-manager`).

| Metric | emerald (self-hosted buildbot-nix) | nix-ci.com (hosted SaaS) |
| --- | --- | --- |
| **Eval Wall-Clock Time** | ~45s full flake eval across 32 threads (`nix-eval-jobs`) | ~60–90s subject to SaaS queue |
| **Worker Concurrency** | 16 dedicated parallel local workers | Limited SaaS concurrent runner slots |
| **Cache Push / Ingestion** | Instant local push to Attic `cache-local` at NVMe LAN speeds | Over WAN to SaaS cache |
| **Flaky Failures** | 0 flakes on `x86_64-linux` checks; memory/CPU limits hold | Occasional network/cache fetch flakiness |
| **PR Status Reporting** | Web UI only (`ci.deepwatercreature.com`) under pull-based mode | Automatic commit status checks on PRs |
| **Host Impact** | RAM bounded <38 GB (`MemoryHigh=64G`), desktop responsive | 0 host CPU/RAM impact |

### Recommendation to Maintainer

Keep NixCI active during the trial for GitHub PR status checks and fork PR evaluation.
Emerald successfully offloads heavy checks and populates the Attic binary cache
for local fleet machines. If GitHub PR status checks directly on pull requests
are desired without relying on NixCI, implement `nch-ktp.5` (Caddy webhook route)
before reducing or terminating the nix-ci.com subscription.

## Outcome

2026-12-19: step 3 taken for the binary cache. The NixCI worker had already
been retired (`#159`), and PR checks now come from buildbot-nix on emerald.
No host pulls from `cache.nix-ci.com` any more: the substituter, the
`nix-ci:` trusted key, `netrc-file`, the `nix-ci-netrc` prompt, the
`nix-cache-auth/netrc` var and the unused `nix-ci-cache-auth` aspect were
removed. The `nix-cache-auth/attic-token` var stays for Attic pushes. The
`nix-cache-auth` check fails if any host advertises `nix-ci.com` again.
