# Baseline SSH and kernel hardening for non-router hosts (servers, Proxmox
# guests, and workstations).
# WHY: docs/decisions/0006-host-hardening.md (nch-sny.42). Routers keep
# router-hardening (nix-router-optimized's router-security-hardened).
{
  config,
  den,
  lib,
  ...
}:
let
  # Unused legacy/exotic network protocols; excludes filesystems (cifs, nfs)
  # and workstation peripherals (bluetooth, uvcvideo, thunderbolt).
  blacklistedProtocols = [
    "ax25"
    "netrom"
    "rose"
    "dccp"
    "sctp"
    "rds"
    "tipc"
    "n-hdlc"
    "decnet"
    "econet"
    "af_802154"
    "ipx"
    "appletalk"
    "psnap"
    "p8023"
    "p8022"
    "can"
    "atm"
  ];

  # WHY: shared with the VM test below.
  hardening = {
    services.openssh.settings = {
      # PAM already denies keyboard-interactive when PasswordAuthentication is
      # false; stop advertising it too (matches srvos and router-hardening).
      KbdInteractiveAuthentication = false;
      PasswordAuthentication = false;
      X11Forwarding = lib.mkDefault false;
    };

    boot.blacklistedKernelModules = blacklistedProtocols;
    # WHY: boot.blacklistedKernelModules only blocks auto-loading; install
    # /bin/false also blocks explicit modprobe or socket-triggered loads.
    boot.extraModprobeConfig = lib.concatMapStringsSep "\n" (
      mod: "install ${mod} /bin/false"
    ) blacklistedProtocols;

    # WHY: priority 900 beats NixOS's built-in mkDefault (1000) for keys like
    # kernel.kptr_restrict while still letting individual hosts override at
    # normal priority (100).
    boot.kernel.sysctl = lib.mapAttrs (_: lib.mkOverride 900) {
      "kernel.kptr_restrict" = 2;
      "kernel.dmesg_restrict" = 1;
      # GOTCHA: unprivileged_bpf_disabled = 1 cannot be reset to 0 without reboot.
      "kernel.unprivileged_bpf_disabled" = 1;
      "net.core.bpf_jit_harden" = 2;
      "fs.suid_dumpable" = 0;
      "fs.protected_hardlinks" = 1;
      "fs.protected_symlinks" = 1;
      "fs.protected_fifos" = 2;
      "fs.protected_regular" = 2;
      "net.ipv4.tcp_syncookies" = 1;
      "net.ipv4.tcp_rfc1337" = 1;
      "net.ipv4.conf.all.accept_redirects" = 0;
      "net.ipv4.conf.default.accept_redirects" = 0;
      "net.ipv6.conf.all.accept_redirects" = 0;
      "net.ipv6.conf.default.accept_redirects" = 0;
      "net.ipv4.conf.all.send_redirects" = 0;
      "net.ipv4.conf.default.send_redirects" = 0;
      "net.ipv4.conf.all.accept_source_route" = 0;
      "net.ipv4.conf.default.accept_source_route" = 0;
      "net.ipv6.conf.all.accept_source_route" = 0;
      "net.ipv6.conf.default.accept_source_route" = 0;
    };
  };
in
{
  den.aspects.host-hardening.nixos = hardening;

  perSystem =
    { pkgs, ... }:
    let
      # WHY: no host includes the aspect yet (rollout: nch-sny.115), so the
      # options are checked on a real host's configuration with it added.
      host = (config.flake.nixosConfigurations.quartz.extendModules { modules = [ hardening ]; }).config;
    in
    {
      checks.host-hardening-options =
        assert host.boot.kernel.sysctl."kernel.kptr_restrict" == 2;
        assert host.boot.kernel.sysctl."kernel.dmesg_restrict" == 1;
        assert host.boot.kernel.sysctl."kernel.unprivileged_bpf_disabled" == 1;
        assert host.boot.kernel.sysctl."net.core.bpf_jit_harden" == 2;
        assert host.boot.kernel.sysctl."fs.suid_dumpable" == 0;
        assert !host.services.openssh.settings.KbdInteractiveAuthentication;
        assert !host.services.openssh.settings.PasswordAuthentication;
        assert !host.services.openssh.settings.X11Forwarding;
        # Must NOT force settings that break debuggers, console recovery, or workstation peripherals.
        assert !(host.boot.kernel.sysctl ? "kernel.yama.ptrace_scope");
        assert !(host.boot.kernel.sysctl ? "kernel.sysrq");
        assert lib.elem "tipc" host.boot.blacklistedKernelModules;
        assert !(lib.elem "cifs" host.boot.blacklistedKernelModules);
        assert !(lib.elem "bluetooth" host.boot.blacklistedKernelModules);
        assert !(lib.elem "uvcvideo" host.boot.blacklistedKernelModules);
        pkgs.runCommand "host-hardening-options" { } "touch $out";

      checks.host-hardening = pkgs.testers.runNixOSTest {
        name = "host-hardening";
        nodes.machine = {
          imports = [ hardening ];
          services.openssh.enable = true;
        };
        testScript = ''
          machine.wait_for_unit("multi-user.target")
          machine.wait_for_unit("systemd-sysctl.service")
          for key, value in {
              "kernel.kptr_restrict": "2",
              "kernel.dmesg_restrict": "1",
              "kernel.unprivileged_bpf_disabled": "1",
              "net.core.bpf_jit_harden": "2",
              "fs.suid_dumpable": "0",
              "net.ipv4.tcp_syncookies": "1",
              "net.ipv4.tcp_rfc1337": "1",
          }.items():
              got = machine.succeed(f"sysctl -n {key}").strip()
              assert got == value, f"{key}: {got}"
          machine.succeed("modinfo tipc")
          status, output = machine.execute("modprobe tipc 2>&1")
          assert status != 0 and "/bin/false' for module tipc: retcode 1" in output, output
          machine.fail("lsmod | grep -qw tipc")
          methods = machine.succeed("sshd -T | grep -i kbdinteractive")
          assert "no" in methods.split(), methods
          x11 = machine.succeed("sshd -T | grep -i x11forwarding")
          assert "no" in x11.split(), x11
        '';
      };
    };
}
