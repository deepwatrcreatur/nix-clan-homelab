# `homeserver` LXC migration (`nch-sny.16`)

Status: **Migrated** (`migrated = true` in `inventory/hosts.nix`; cut over and verified 2026-12-01).

`homeserver` (`10.10.11.69`, alias `semaphore`) is a Proxmox LXC guest running home automation, fleet dashboards, Ansible UI, and infrastructure services.

## Service aspects

| Aspect | Service | Ports | Secret generator |
| --- | --- | --- | --- |
| `service-homebridge` | Homebridge + Govee child bridge | TCP 8581, 42140 | None |
| `service-semaphore` | Semaphore Ansible UI (`nix-semaphore`) | TCP 3000 | None |
| `service-roundtable` | Roundtable discussion orchestrator | TCP 4000 | `roundtable-secrets` (shared with `vaglio`) |
| `service-rustdesk-server` | RustDesk `hbbs` + `hbbr` | TCP 21115–21119, 5443; UDP 21116 | None |
| `service-gatus` | Fleet Status dashboard (from `config.homelab.hosts`). Checks the Nix cache (`attic-cache`, 5001) apart from Attic Observatory (8082): Observatory reads a snapshot of Attic's database, so it can be up while the cache is down | TCP 8085 | None |
| `service-homepage` | Homelab landing dashboard; links Attic Observatory on emerald | TCP 8082 | None |
| `service-aruba-instant-on` | Aruba Instant On Prometheus exporter | TCP 9590 | `aruba-instant-on-credentials` |
| `iperf3` | Network throughput test server | TCP/UDP 5201 | None |
| `declarative-runtime` | OpenTofu declarative runtime providers | None | None |

## Pre-deploy secret provisioning

`roundtable-secrets` is a shared Clan var generator whose encrypted recipients already include `homeserver`.

Before deploying `homeserver`, provision the per-machine `aruba-instant-on-credentials` generator with the real credentials migrated from Unified's `aruba-instant-on-credentials.age`:

| Generator | File | Mode | Expected env-file contents |
| --- | --- | --- | --- |
| `aruba-instant-on-credentials` | `env` | `0400` | `AIO_USERNAME=...`, `AIO_PASSWORD=...` |

Provision from the dev shell:

```bash
nix develop -c clan-admin vars generate homeserver
```

Then verify the full machine closure builds (`nix build .#nixosConfigurations.homeserver.config.system.build.toplevel`) and coordinate the live cutover under `nch-sny.16`.
