# WHY: iVentoy keeps its server IP and DHCP mode in binary state set only
# through its API; this boots a diskless UEFI client through Kea and iVentoy
# to prove the module sets both and the PXE service really serves
# (docs/pxe-audit.md).
{ inputs, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      qemu = (import "${inputs.nixpkgs}/nixos/lib/qemu-common.nix" { inherit (pkgs) lib stdenv; }).qemuBinary pkgs.qemu_test;
      node = "10.10.10.4";
      vip = "10.10.10.1";
      clientMac = "52:54:00:00:00:98";
    in
    lib.mkIf (system == "x86_64-linux") {
      checks.iventoy = pkgs.testers.runNixOSTest {
        name = "iventoy";
        globalTimeout = 900;
        node.pkgsReadOnly = false;

        nodes.router =
          { config, ... }:
          {
            imports = [ ./_nixos/iventoy.nix ];
            nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "iventoy-free";
            virtualisation = {
              vlans = [ 1 ];
              memorySize = 2048;
            };
            networking = {
              useNetworkd = true;
              useDHCP = false;
              firewall.enable = false;
            };
            # Like elitedesk: the node address plus the VRRP gateway.
            systemd.network.networks."10-lan" = {
              matchConfig.Name = "eth1";
              address = [
                "${node}/24"
                "${vip}/24"
              ];
            };
            services.kea.dhcp4 = {
              enable = true;
              settings = {
                interfaces-config.interfaces = [ "eth1" ];
                lease-database = {
                  type = "memfile";
                  persist = true;
                  name = "/var/lib/kea/dhcp4.leases";
                };
                client-classes = config.services.iventoy.keaClientClasses;
                subnet4 = [
                  {
                    id = 1;
                    subnet = "10.10.10.0/24";
                    pools = [ { pool = "10.10.10.100 - 10.10.10.120"; } ];
                    next-server = node;
                    option-data = [
                      {
                        name = "tftp-server-name";
                        data = node;
                      }
                    ];
                  }
                ];
              };
            };
            environment.systemPackages = [ pkgs.curl ];
            services.iventoy = {
              enable = true;
              serverAddress = node;
              images."netboot.xyz.iso" = pkgs.fetchurl {
                url = "https://github.com/netbootxyz/netboot.xyz/releases/download/3.0.3/netboot.xyz.iso";
                hash = "sha256-IgawXBx6jsenpDVt1fgR4ZyAgdfV4ryFbx8/QFnF/tE=";
              };
              openFirewall = false;
            };
          };

        testScript = ''
          import json
          import os
          import pathlib
          import shutil

          def api(method):
              out = router.succeed(
                  "curl -sf -X POST -H 'Content-Type: application/json' "
                  f"--data '{{\"method\":\"{method}\"}}' http://127.0.0.1:26000/iventoy/json"
              )
              return json.loads(out)

          router.start()
          router.wait_for_unit("kea-dhcp4-server.service")
          router.wait_for_unit("iventoy.service")

          with subtest("the module sets ExternalNet mode and the server IP"):
              assert api("query_status")["status"] == "running", api("query_status")
              # ExternalNet: Kea keeps DHCP and names the loader.
              assert api("get_dhcp_mode")["dhcp_mode"] == 2, api("get_dhcp_mode")
              assert "1.0.53" in api("sysinfo")["version"]
              router.wait_for_open_port(16000, "${node}")
              router.succeed("ss -lunp | grep -E ':69\\b' | grep -q ld-linux")
              # iVentoy leaves DHCP to Kea.
              router.fail("ss -lunp | grep -E '0.0.0.0:67\\b|${node}:67\\b' | grep -q ld-linux")

          with subtest("a restart comes back running"):
              router.succeed("systemctl restart iventoy.service")
              assert api("query_status")["status"] == "running"
              assert api("get_dhcp_mode")["dhcp_mode"] == 2

          with subtest("a diskless UEFI client reaches iVentoy's menu"):
              client = create_machine(" ".join([
                  "${qemu}",
                  "-m 1024",
                  "-netdev vde,id=lan,sock=$QEMU_VDE_SOCKET_1",
                  "-device virtio-net-pci,netdev=lan,mac=${clientMac},romfile=",
                  "-drive if=pflash,format=raw,unit=0,readonly=on,file=${pkgs.OVMF.firmware}",
                  "-drive if=pflash,format=raw,unit=1,file=vars.fd",
              ]), name="client")
              os.makedirs(client.state_dir, exist_ok=True)
              shutil.copyfile("${pkgs.OVMF.variables}", pathlib.Path(client.state_dir) / "vars.fd")
              client.start()
              try:
                  router.wait_until_succeeds("grep -q ${clientMac} /var/lib/kea/dhcp4.leases", timeout=180)
                  # Firmware: Kea's class, the loader over TFTP, iVentoy's
                  # iPXE over HTTP; iPXE: its own class, then iVentoy's menu.
                  client.wait_for_console_text(r"NBP filename is uefi/iventoy_loader\.efi", timeout=180)
                  client.wait_for_console_text(r"16000/sboot/loader/ipxe\.x64\.snponly\.efi\.\.\. ok", timeout=120)
                  # iVentoy's menu script for this client, then its graphical menu.
                  client.wait_for_console_text(r"Filename: iventoy_loader_16000_uefi", timeout=120)
                  client.wait_for_console_text(r"bytes \[script\]", timeout=60)
                  client.wait_for_console_text(r"tarfs/loader/logo_1024x768\.png\.\.\. ok", timeout=60)
              finally:
                  router.succeed("tail -60 /var/lib/iventoy/log/log.txt >&2")
                  client.crash()
        '';
      };
    };
}
