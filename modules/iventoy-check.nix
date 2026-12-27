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
                      {
                        name = "boot-file-name";
                        data = "iventoy_loader_${toString config.services.iventoy.httpPort}";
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

          with subtest("the module sets External mode and the server IP"):
              assert api("query_status")["status"] == "running", api("query_status")
              assert api("get_dhcp_mode")["dhcp_mode"] == 1, api("get_dhcp_mode")
              assert "1.0.53" in api("sysinfo")["version"]
              router.wait_for_open_port(16000, "${node}")
              router.succeed("ss -lunp | grep -E ':69\\b' | grep -q ld-linux")
              # External mode leaves DHCP to Kea.
              router.fail("ss -lunp | grep -E '0.0.0.0:67\\b|${node}:67\\b' | grep -q ld-linux")

          with subtest("a restart comes back running"):
              router.succeed("systemctl restart iventoy.service")
              assert api("query_status")["status"] == "running"
              assert api("get_dhcp_mode")["dhcp_mode"] == 1

          with subtest("a diskless UEFI client fetches iVentoy's loader"):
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
                  # The loader comes over TFTP, then iVentoy's menu over HTTP.
                  router.wait_until_succeeds(
                      "grep -iE 'tftp.*(send|finish|complete)|http.*(GET|request).*(boot|loader|menu)' /var/lib/iventoy/log/log.txt",
                      timeout=180,
                  )
              finally:
                  router.succeed("tail -60 /var/lib/iventoy/log/log.txt >&2")
                  client.crash()
        '';
      };
    };
}
