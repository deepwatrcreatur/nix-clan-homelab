{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.iventoy;
  defaultPackage = pkgs.callPackage ../_packages/iventoy-free.nix { };
  # The values of the web UI's DHCP mode selector.
  dhcpModes = {
    internal = 0;
    external = 1;
    externalNet = 2;
    proxy = 3;
    proxyNet = 4;
  };
  api = "http://127.0.0.1:${toString cfg.webUiPort}/iventoy/json";
  # WHY: iVentoy keeps its server IP and DHCP mode in the binary
  # data/config.dat, written only through its API; set both at every start
  # so the repo decides them (docs/pxe-audit.md).
  configure = pkgs.writeShellApplication {
    name = "iventoy-configure";
    runtimeInputs = [ pkgs.curl pkgs.jq pkgs.coreutils ];
    text = ''
      call() {
        curl -sS --fail -m 10 -X POST -H 'Content-Type: application/json' --data "$1" ${api}
      }
      status() {
        call '{"method":"query_status"}' | jq -r .status
      }
      wait_status() {
        for _ in $(seq "$2"); do
          [ "$(status)" = "$1" ] && return 0
          sleep 1
        done
        echo "iventoy-configure: status is $(status), not $1, after $2 s" >&2
        return 1
      }
      expect_success() {
        result="$(jq -r .result <<<"$1")"
        if [ "$result" != success ]; then
          echo "iventoy-configure: $2 failed: $result" >&2
          exit 1
        fi
      }

      for _ in $(seq 60); do
        call '{"method":"query_status"}' >/dev/null 2>&1 && break
        sleep 1
      done

      if [ "$(status)" = running ]; then
        expect_success "$(call '{"method":"stop_server"}')" stop_server
        wait_status stopped 60
      fi

      # INVARIANT: the mode is set while the service is stopped; `internal`
      # would answer DHCP next to Kea.
      expect_success "$(call '{"method":"set_dhcp_mode","dhcp_mode":${toString dhcpModes.${cfg.dhcpMode}}}')" set_dhcp_mode
      mode="$(call '{"method":"get_dhcp_mode"}' | jq .dhcp_mode)"
      if [ "$mode" != ${toString dhcpModes.${cfg.dhcpMode}} ]; then
        echo "iventoy-configure: DHCP mode is $mode after setting it" >&2
        exit 1
      fi

      entry=""
      for _ in $(seq 60); do
        list="$(call '{"method":"sys_ip_list"}')"
        if ! entry="$(jq -c --arg ip ${lib.escapeShellArg cfg.serverAddress} '[.. | objects | select(.ip? == $ip)] | first // empty' <<<"$list")"; then
          echo "iventoy-configure: unexpected sys_ip_list reply: $list" >&2
          exit 1
        fi
        [ -n "$entry" ] && break
        sleep 1
      done
      if [ -z "$entry" ]; then
        echo "iventoy-configure: ${cfg.serverAddress} is not an address of this host" >&2
        exit 1
      fi

      expect_success "$(call "$(jq -c '{method: "start_server", ip, mask, gw, pool_begin, pool_end, dns_server}' <<<"$entry")")" start_server
      wait_status running 120
    '';
  };
  runtimeLibraryPath = lib.makeLibraryPath [
    pkgs.glib
    pkgs.libevent
    pkgs.wimlib
    pkgs.hivex
  ];
in
{
  options.services.iventoy = {
    enable = lib.mkEnableOption "iVentoy PXE ISO menu server";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      description = "iVentoy package to run.";
    };

    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/iventoy";
      description = "Writable iVentoy runtime directory.";
    };

    isoDir = lib.mkOption {
      type = lib.types.str;
      default = "/srv/pxe/images";
      description = "Directory containing ISO files shown in the iVentoy boot menu.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open iVentoy HTTP, web UI, TFTP, and PXE proxy ports in the NixOS firewall.";
    };

    httpPort = lib.mkOption {
      type = lib.types.port;
      default = 16000;
      description = "iVentoy HTTP boot content port.";
    };

    webUiPort = lib.mkOption {
      type = lib.types.port;
      default = 26000;
      description = "iVentoy web UI port.";
    };

    tftpPort = lib.mkOption {
      type = lib.types.port;
      default = 69;
      description = "iVentoy TFTP port.";
    };

    proxyDhcpPort = lib.mkOption {
      type = lib.types.port;
      default = 4011;
      description = "iVentoy PXE proxy DHCP port.";
    };

    nbdPort = lib.mkOption {
      type = lib.types.port;
      default = 10809;
      description = "iVentoy NBD port, used by booted images to read their ISO.";
    };

    serverAddress = lib.mkOption {
      type = lib.types.str;
      example = "10.10.10.4";
      description = ''
        Local IPv4 address the PXE service runs on. Set through iVentoy's API
        at every start; it must be an address of this host.
      '';
    };

    images = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = { };
      example = lib.literalExpression ''{ "netboot.xyz.iso" = pkgs.fetchurl { ... }; }'';
      description = ''
        ISO images copied into `isoDir` at every start, by file name. Images
        the module installed and no longer lists are removed; other files in
        `isoDir` are left alone. iVentoy will not start PXE without at least
        one image.
      '';
    };

    dhcpMode = lib.mkOption {
      type = lib.types.enum (lib.attrNames dhcpModes);
      default = "externalNet";
      description = ''
        iVentoy's DHCP mode. `externalNet` leaves DHCP entirely to another
        server, which names the loader per client architecture (see
        `keaClientClasses`). `external` also needs UDP 67 to watch DHCP, so it
        cannot share a host with Kea; `internal` makes iVentoy a DHCP server.
      '';
    };

    keaClientClasses = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      readOnly = true;
      description = ''
        Kea DHCPv4 client classes that send each architecture iVentoy's loader
        in `externalNet` mode: BIOS and UEFI PXE over TFTP, UEFI HTTP boot over
        HTTP. Add them to `services.kea.dhcp4.settings.client-classes`; the
        subnet must not set its own boot file, which Kea would prefer.
      '';
    };
  };

  config = lib.mkMerge [
  {
    # UPSTREAM: loader names for iVentoy 1.0.51+ in ExternalNet mode,
    # https://www.iventoy.com/en/doc_ext_dhcp.html
    services.iventoy.keaClientClasses =
      let
        # iVentoy's own iPXE, chained from the loader, asks again with user
        # class iVentoy-<mac> (iVentoys- over HTTPS) and accepts only
        # iventoy_loader_<httpPort>_<arch>, from which it reads the port.
        ipxe = "substring(option[77].hex,0,7) == 'iVentoy'";
        firmware = "not (${ipxe})";
        pxe = "substring(option[60].hex,0,9) == 'PXEClient'";
        bios = "option[93].hex == 0x0000";
        uefi = "(option[93].hex == 0x0007 or option[93].hex == 0x0009)";
        port = toString cfg.httpPort;
      in
      [
        {
          name = "iventoy-ipxe-bios";
          test = "${ipxe} and ${bios}";
          next-server = cfg.serverAddress;
          boot-file-name = "iventoy_loader_${port}_bios";
        }
        {
          name = "iventoy-ipxe-uefi";
          test = "${ipxe} and ${uefi}";
          next-server = cfg.serverAddress;
          boot-file-name = "iventoy_loader_${port}_uefi";
        }
        # UPSTREAM: firmware loader names for iVentoy 1.0.51+ in ExternalNet
        # mode, https://www.iventoy.com/en/doc_ext_dhcp.html
        {
          name = "iventoy-bios";
          test = "${firmware} and ${pxe} and ${bios}";
          next-server = cfg.serverAddress;
          boot-file-name = "bios/iventoy_loader.bin";
        }
        {
          name = "iventoy-uefi";
          test = "${firmware} and ${pxe} and ${uefi}";
          next-server = cfg.serverAddress;
          boot-file-name = "uefi/iventoy_loader.efi";
        }
        {
          name = "iventoy-uefi-http";
          test = "${firmware} and substring(option[60].hex,0,10) == 'HTTPClient' and option[93].hex == 0x0010";
          boot-file-name = "http://${cfg.serverAddress}:${port}/hboot/loader/uefi/iventoy_loader.efi";
          # UEFI ignores the offer unless the server names itself HTTPClient too.
          option-data = [
            {
              name = "vendor-class-identifier";
              data = "HTTPClient";
              always-send = true;
            }
          ];
        }
    ];
  }
  (lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.all (name: builtins.match "[A-Za-z0-9._+-]+\\.iso" name != null) (lib.attrNames cfg.images);
        message = "services.iventoy.images: names must be plain *.iso file names.";
      }
    ];

    systemd.tmpfiles.rules = [
      "d ${cfg.stateDir} 0755 root root -"
      "d ${cfg.isoDir} 0755 root root -"
    ];

    systemd.services.iventoy = {
      description = "iVentoy PXE ISO menu server";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      unitConfig.RequiresMountsFor = cfg.isoDir;

      path = with pkgs; [
        bash
        coreutils
        diffutils
        gnugrep
        procps
      ];

      # WHY: the package's files are refreshed at every start so an upgrade
      # replaces them; only config.dat, logs and user scripts are state.
      preStart = ''
        set -euo pipefail

        install -d -m 0755 "${cfg.stateDir}"
        install -d -m 0755 "${cfg.stateDir}/data" "${cfg.stateDir}/log/history" "${cfg.stateDir}/log/client" "${cfg.stateDir}/repo"

        for dir in lib doc driver; do
          rm -rf "${cfg.stateDir}/$dir"
          if [ -e "${cfg.package}/share/iventoy/$dir" ]; then
            cp -a "${cfg.package}/share/iventoy/$dir" "${cfg.stateDir}/$dir"
          fi
        done
        install -m 0755 "${cfg.package}/share/iventoy/iventoy.sh" "${cfg.stateDir}/iventoy.sh"

        for file in "${cfg.package}"/share/iventoy/data/*; do
          name="$(basename "$file")"
          if [ "$name" != config.dat ]; then
            install -m 0644 "$file" "${cfg.stateDir}/data/$name"
          fi
        done

        install -d -m 0755 "${cfg.stateDir}/user"
        cp -a --no-clobber "${cfg.package}/share/iventoy/user/." "${cfg.stateDir}/user/"
        chmod -R u+w "${cfg.stateDir}/user"

        rm -rf "${cfg.stateDir}/iso"
        ln -s "${cfg.isoDir}" "${cfg.stateDir}/iso"

        install -d -m 0755 "${cfg.isoDir}"
        managed="${cfg.stateDir}/managed-images"
        touch "$managed"
        while IFS= read -r name; do
          case " ${lib.concatStringsSep " " (lib.attrNames cfg.images)} " in
            *" $name "*) ;;
            *) rm -f "${cfg.isoDir}/$name" ;;
          esac
        done < "$managed"
        : > "$managed"
        ${lib.concatStrings (lib.mapAttrsToList (name: path: ''
          if ! cmp -s ${path} ${lib.escapeShellArg "${cfg.isoDir}/${name}"}; then
            install -m 0644 ${path} ${lib.escapeShellArg "${cfg.isoDir}/${name}"}
          fi
          echo ${lib.escapeShellArg name} >> "$managed"
        '') cfg.images)}
      '';

      serviceConfig = {
        Type = "simple";
        WorkingDirectory = cfg.stateDir;
        # WHY: no IVENTOY_AUTO_RUN; it would start with the saved IP and
        # mode before ExecStartPost sets them.
        Environment = [
          "IVENTOY_API_ALL=1"
          "IVENTOY_NO_DAEMON_MODE=1"
        ];
        ExecStartPost = lib.getExe configure;
        TimeoutStartSec = "5min";
        ExecStart = "${pkgs.glibc}/lib/ld-linux-x86-64.so.2 --library-path ${cfg.stateDir}/lib/lin64:${runtimeLibraryPath} ${cfg.stateDir}/lib/iventoy";
        Restart = "on-failure";
        RestartSec = "10s";
      };
    };

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [
        cfg.httpPort
        cfg.webUiPort
        cfg.nbdPort
      ];
      allowedUDPPorts = [
        cfg.tftpPort
        cfg.proxyDhcpPort
      ];
    };
  })
  ];
}
