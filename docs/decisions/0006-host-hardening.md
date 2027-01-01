# 0006: SSH and kernel hardening for non-router hosts

Status: **Accepted** (2026-11-29, `nch-sny.42`).
Context: [`docs/router-hardening.md`](../router-hardening.md), [decision 0003](0003-upstream-first.md).

## Upstream comparison

Before writing a local hardening aspect for servers, Proxmox guests, and
workstations, we evaluated the three upstream candidates:

1. **`nixpkgs` `profiles/hardened.nix`**: removed in NixOS 26.05
   (`nixos/modules/profiles/hardened.nix` is now a `mkRemovedOptionModule` stub).
2. **`nix-community/srvos`**:
   - `nixos/common/openssh.nix` sets `KbdInteractiveAuthentication = false`,
     `PasswordAuthentication = false`, `X11Forwarding = false`,
     `UseDns = false`, `StreamLocalBindUnlink = true`, and forces
     `authorizedKeysFiles = [ "/etc/ssh/authorized_keys.d/%u" ]`.
   - `nixos/server` is an opinionated server bundle (`timeZone = "UTC"`,
     `users.mutableUsers = false`, `systemd.enableEmergencyMode = false`,
     `systemd.network.wait-online.enable = false`, `services.userborn.enable = true`)
     that conflicts with `nixos-base`, `console-password`, and Clan defaults.
   - Neither `srvos` `common` nor `server` sets kernel sysctl hardening
     (`kptr_restrict`, `dmesg_restrict`, `unprivileged_bpf_disabled`,
     `bpf_jit_harden`, `suid_dumpable`) or uncommon protocol module blacklisting.
3. **`nix-router-optimized` `router-security-hardened`**:
   - Covers routers (`modules/aspects/router-hardening.nix`), including router-only
     defaults (loose `rp_filter` reset service, blocking desktop peripherals like
     `bluetooth`, `uvcvideo`, and `thunderbolt`).

## Decision

Keep `router-hardening` on `nix-router-optimized` for routers, and add a small,
composable **`host-hardening` aspect** (`modules/aspects/host-hardening.nix`)
for non-router hosts (servers, Proxmox guests, and workstations):

- **SSH**:
  - `KbdInteractiveAuthentication = false` (matches `srvos` and `router-hardening`;
    PAM already refuses it, so stop advertising it).
  - `PasswordAuthentication = false`, `X11Forwarding = lib.mkDefault false`.
  - Leave `authorizedKeysFiles` to NixOS/Clan so Clan CA host certificates and
    operator keys keep working unchanged.
- **Kernel sysctls** (safe for servers, VMs, and workstations):
  - `kernel.kptr_restrict = 2`, `kernel.dmesg_restrict = 1`
  - `kernel.unprivileged_bpf_disabled = 1`, `net.core.bpf_jit_harden = 2`
  - `fs.suid_dumpable = 0`
  - `fs.protected_hardlinks = 1`, `fs.protected_symlinks = 1`,
    `fs.protected_fifos = 2`, `fs.protected_regular = 2`
  - `net.ipv4.tcp_syncookies = 1`, `net.ipv4.tcp_rfc1337 = 1`
  - Disable ICMP redirects and source routing on IPv4 and IPv6.
- **Uncommon network protocol modules**:
  - Blacklist and refuse explicit `modprobe` (`install <mod> /bin/false`) for
    unused legacy protocols (`ax25`, `netrom`, `rose`, `dccp`, `sctp`, `rds`,
    `tipc`, `n-hdlc`, `decnet`, `econet`, `af_802154`, `ipx`, `appletalk`,
    `psnap`, `p8023`, `p8022`, `can`, `atm`).

## Excluded on purpose

| Setting | Why excluded |
| --- | --- |
| `kernel.yama.ptrace_scope` > 1 | Breaks debuggers (`gdb`, `lldb`, `strace`) on workstations and dev hosts. |
| `kernel.sysrq = 0` | Breaks console recovery. |
| `lockdown=confidentiality`, `module.sig_enforce=1` | Blocks unsigned kernel modules and debugging tools. |
| `page_poison=1`, `slab_nomerge`, `bpf_jit_enable = false` | Unmeasured performance overhead; `bpf_jit_harden = 2` covers JIT spraying. |
| Blocking `bluetooth`, `uvcvideo`, `thunderbolt`, `cifs`, `nfs` | Needed by workstations (`lattitude`, `phoenix`) and Synology mounts. |

## Rollout and future work

- Applied first to `clan-spike` (non-router VM, retired 2026-12-28) with option and VM checks.
- Since `nch-sny.115`, `emerald`, `phoenix`, `lattitude` and `quartz` include
  `den.aspects.host-hardening`. `checks.host-hardening-options` fails when a
  new non-router machine lacks it.
- Containers (`podman`, `authentik-host`) do not: they share the kernel of
  `quartz`, which sets these sysctls for them, and cannot set most of them
  themselves. Their SSH already refuses passwords.
- `kptr_restrict = 2` hides kernel addresses from root too, so `perf` shows no
  kernel symbols. Lift it for a session with `sysctl kernel.kptr_restrict=0`.
- Revisit a capability-based systemd sandbox baseline when LXC services migrate.
