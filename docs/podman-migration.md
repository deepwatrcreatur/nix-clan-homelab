# `podman` LXC migration (`nch-sny.15`)

Status: **Migrated** (`migrated = true` in `inventory/hosts.nix`; cut over and verified 2026-12-01).

`podman` (`10.10.11.84`, alias `plex`) was a Proxmox LXC guest (since 2026-12-28 an Incus container on quartz, [quartz.md](quartz.md#containers-from-pve-rog-nch-sny127)) running 8 declarative Podman container stacks via `modules/_nixos/container-stack.nix` and `modules/aspects/podman-base.nix`.

## Service aspects

| Aspect | Containers | Network / Host ports | Secret generator |
| --- | --- | --- | --- |
| `service-plex` | `plex` | `host` / TCP 3005, 8324, 32400, 32469; UDP 1900, 32410, 32412–32414 | None |
| `service-homeassistant` | `homeassistant` | `host` / TCP 8123 | None |
| `service-scrypted` | `scrypted` | `host` / TCP 10443 | None |
| `service-netalertx` | `netalertx` | `host` / TCP 20211 | None |
| `service-paperless` | `paperless-ngx`, `paperless-db`, `paperless-redis` | `paperless` bridge + `paperless-host-proxy` TCP 18000 → 8000 | `paperless-secrets` |
| `service-nightscout` | `nightscout`, `nightscout-mongo` | `nightscout` bridge + `nightscout-host-proxy` TCP 11337 → 1337 | `nightscout-secrets` |
| `service-librelinkup` | `librelinkup-bridge` | `nightscout` bridge | `librelinkup-secrets` |
| `service-graylog` | `graylog`, `opensearch`, `mongodb` | `graylog` bridge / TCP 9000, UDP 1514 | `graylog-secrets` |

## Pre-deploy secret provisioning

The build-only candidate check (`checks.x86_64-linux.podman-candidate`) verifies that all four per-machine Clan var generators are declared and wired into the container stacks, but does **not** store placeholder secret values in git.

Before deploying `podman`, provision the four per-machine secret generators with the real environment files migrated from Unified's agenix secrets:

| Generator | File | Mode | Expected env-file contents |
| --- | --- | --- | --- |
| `paperless-secrets` | `db-password` | `0440` | `POSTGRES_PASSWORD=...`, `PAPERLESS_DBPASS=...` |
| `paperless-secrets` | `secret-key` | `0400` | `PAPERLESS_SECRET_KEY=...` (mounted into `paperless-ngx` only) |
| `paperless-secrets` | `authentik-oidc` | `0440` | `PAPERLESS_SOCIALACCOUNT_PROVIDERS=...` |
| `nightscout-secrets` | `api-secret` | `0440` | `API_SECRET=...` |
| `librelinkup-secrets` | `env` | `0440` | `LINK_UP_USERNAME=...`, `LINK_UP_PASSWORD=...`, `NIGHTSCOUT_API_TOKEN=...` |
| `graylog-secrets` | `env` | `0440` | `GRAYLOG_PASSWORD_SECRET=...`, `GRAYLOG_ROOT_PASSWORD_SHA2=...` |

Provision from the dev shell:

```bash
nix develop -c clan-admin vars generate podman
```

Then verify the full machine closure builds (`nix build .#nixosConfigurations.podman.config.system.build.toplevel`) and coordinate the live cutover under `nch-sny.15`.
