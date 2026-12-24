# Network boot of the NixOS rescue images through plain iPXE, in place of
# iVentoy (docs/pxe-audit.md#decision, docs/rescue.md#network-boot).
#
# Firmware gets ipxe.efi over TFTP (PXE) or HTTP (UEFI HTTP boot); iPXE then
# gets the menu, and the menu loads the active release from `root`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.rescue-pxe;
  url = "http://${cfg.address}";

  menu = pkgs.writeText "menu.ipxe" ''
    #!ipxe
    :menu
    menu Homelab network boot
    item local Boot from the local disk
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (id: text: "item ${id} ${text}") cfg.entries)}
    item shell iPXE shell
    choose --default ${cfg.defaultEntry} --timeout ${toString (cfg.timeoutSec * 1000)} entry || goto local
    goto ''${entry}

    :local
    # Hands back to the firmware, which tries its next boot entry.
    exit 1

    :shell
    shell
    goto menu

    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (id: _: ''
        :${id}
        chain ${url}/rescue/current/${id}/netboot.ipxe || goto failed
      '') cfg.entries
    )}
    :failed
    echo Could not load the image from ${url}/rescue/current. Is a release active?
    prompt --timeout 10000 Press any key for the menu ||
    goto menu
  '';

  bootFiles = pkgs.runCommand "rescue-pxe-boot" { } ''
    mkdir $out
    cp ${pkgs.ipxe}/ipxe.efi $out/ipxe.efi
    cp ${menu} $out/menu.ipxe
  '';

  tool = pkgs.writeShellApplication {
    name = "rescue-pxe";
    runtimeInputs = [ pkgs.coreutils ];
    text = "ROOT=${cfg.root}/rescue\n" + builtins.readFile ./rescue-pxe.sh;
  };
in
{
  options.services.rescue-pxe = {
    enable = lib.mkEnableOption "PXE and UEFI HTTP boot of the rescue images through iPXE";
    address = lib.mkOption {
      type = lib.types.str;
      description = "Address clients fetch from: Kea's next-server and the HTTP host.";
    };
    root = lib.mkOption {
      type = lib.types.path;
      default = "/srv/pxe";
      description = "Directory served over HTTP; releases live in its rescue/ directory.";
    };
    # INVARIANT: these IDs are the stable labels of the menu and the directory
    # names inside a release (rescue/release.nix).
    entries = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        rescue = "NixOS rescue, console (8 GB RAM)";
        rescue-graphical = "NixOS rescue, graphical (12 GB RAM)";
      };
      description = "Menu entries: edition name to menu text.";
    };
    defaultEntry = lib.mkOption {
      type = lib.types.str;
      default = "local";
      description = "Entry booted when nobody chooses; `local` continues with the machine's own disk.";
    };
    timeoutSec = lib.mkOption {
      type = lib.types.ints.positive;
      default = 15;
      description = "Seconds before the default entry boots.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ tool ];
    systemd.tmpfiles.rules = [ "d ${cfg.root}/rescue 0755 root root -" ];

    # WHY: dnsmasq (TFTP only), not services.atftpd or tftp-hpa: clients ask the
    # VRRP address and drop answers from any other. Those two answer from the
    # router's own address (checks.rescue-pxe).
    systemd.services.rescue-pxe-tftp = {
      description = "TFTP server for the rescue images' iPXE loader";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      serviceConfig = {
        # port=0 turns DNS off; without a dhcp-range there is no DHCP either.
        ExecStart = "${lib.getExe pkgs.dnsmasq} --keep-in-foreground --conf-file=/dev/null --pid-file= --port=0 --enable-tftp --tftp-root=${bootFiles} --log-facility=-";
        Restart = "on-failure";
        DynamicUser = true;
        AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
        CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
      };
    };

    services.caddy = {
      enable = true;
      virtualHosts.${url}.extraConfig = ''
        handle_path /ipxe/* {
          root * ${bootFiles}
          file_server
        }
        root * ${cfg.root}
        file_server browse
      '';
    };

    # GOTCHA: Kea prefers a subnet's options to a class's, so the subnet must
    # not set a boot file (services.router-kea.dhcp4.pxe).
    services.kea.dhcp4.settings.client-classes = [
      # iPXE itself, loaded by one of the classes below: end the loop.
      {
        name = "rescue-ipxe";
        test = "option[77].hex == 'iPXE'";
        boot-file-name = "${url}/ipxe/menu.ipxe";
      }
      {
        name = "rescue-uefi-pxe";
        test = "not member('rescue-ipxe') and substring(option[60].hex,0,9) == 'PXEClient' and (option[93].hex == 0x0007 or option[93].hex == 0x0009)";
        next-server = cfg.address;
        boot-file-name = "ipxe.efi";
      }
      {
        name = "rescue-uefi-http";
        test = "not member('rescue-ipxe') and substring(option[60].hex,0,10) == 'HTTPClient' and option[93].hex == 0x0010";
        boot-file-name = "${url}/ipxe/ipxe.efi";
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
  };
}
