{
  config,
  inputs,
  lib,
  ...
}:
let
  fleet = config.homelab;
  endpoint = fleet.webServices.paperless;
  machines = config.flake.nixosConfigurations;
  quartz = machines.quartz.config.services;
  backend = machines.${endpoint.host}.config;
  listener = backend.systemd.services.paperless-host-proxy.serviceConfig.ExecStart;
  probes = builtins.filter (probe: probe.name == endpoint.label) quartz.gatus.settings.endpoints;
  cards = lib.concatMap (group: group."Core Applications" or [ ]) quartz.homepage-dashboard.services;
  paperlessCards = builtins.filter (card: card ? "Paperless-ngx") cards;
  routerMatches =
    name:
    let
      services = machines.${name}.config.services;
      records = services.router.dnsZones.${fleet.domain}.staticHosts;
      route = services.caddy.virtualHosts.${endpoint.fqdn}.extraConfig;
    in
    lib.count (alias: alias == endpoint.label) records.${fleet.dns.gateway.name}.aliases == 1
    && lib.elem "reverse_proxy ${endpoint.address}:${toString endpoint.port}" (
      map lib.trim (lib.splitString "\n" route)
    );
in
{
  perSystem = { pkgs, ... }: {
    # The rules are the option types in web-services.nix. Each bad value must
    # be refused with an error that names its field.
    checks.web-service-rules =
      pkgs.runCommand "web-service-rules"
        {
          nativeBuildInputs = [ pkgs.nix ];
          # WHY: tryEval drops the message, so a real evaluator reads this file.
          fixture = pkgs.writeText "web-service-rules.nix" ''
            override:
            let
              lib = import ${inputs.nixpkgs}/lib;
              host = status: ip: { inherit status; addresses = { inherit ip; }; };
              evaluated = lib.evalModules {
                modules = [
                  ${./web-services.nix}
                  {
                    options.homelab = lib.genAttrs [ "hosts" "domain" ] (_: lib.mkOption { });
                    config.homelab = {
                      domain = "example.test";
                      hosts = {
                        podman = host "migrated" "192.0.2.1";
                        planned = host "planned" "192.0.2.2";
                        addressless = host "migrated" null;
                      };
                      webServices.paperless = lib.mapAttrs (_: lib.mkForce) override;
                    };
                  }
                ];
              };
            in
            evaluated.config.homelab.webServices.paperless
          '';
        }
        ''
          export NIX_STATE_DIR=$TMPDIR/nix HOME=$TMPDIR
          evaluate() {
            nix-instantiate --store dummy:// --eval --strict --json -E "import $fixture { $1 }"
          }
          refuses() {
            if evaluate "$1 = $2;" > out 2> err; then
              echo "$1 = $2 was accepted" >&2
              exit 1
            fi
            if ! grep -qF "homelab.webServices.paperless.$1' is not of type" err; then
              echo "$1 = $2 failed without naming the field:" >&2
              cat err >&2
              exit 1
            fi
          }

          # Without a bad value the same fixture works.
          evaluate "" | grep -qF '"url":"https://paperless.example.test"'

          refuses label '"two.labels"'
          refuses label '"-dash"'
          refuses label '""'
          refuses host '"missing"'
          refuses host '"planned"'
          refuses host '"addressless"'
          refuses port 0
          refuses port 65536
          refuses port '"18000"'
          touch $out
        '';

    checks.paperless-web-inventory =
      assert endpoint.url == "https://paperless.${fleet.domain}";
      assert endpoint.address == fleet.hosts.podman.addresses.ip;
      assert endpoint.port == 18000;
      assert lib.all routerMatches [
        "elitedesk"
        "router-backup"
      ];
      assert lib.hasInfix "TCP-LISTEN:${toString endpoint.port}," listener;
      assert lib.elem endpoint.port backend.services.containerStacks.paperless.firewall.allowedTCPPorts;
      assert
        backend.virtualisation.oci-containers.containers.paperless-ngx.environment.PAPERLESS_URL
        == endpoint.url;
      assert
        probes == [
          {
            name = endpoint.label;
            url = endpoint.url;
            group = "Public Services Ingress";
            interval = "60s";
            conditions = [ "[STATUS] < 500" ];
          }
        ];
      assert builtins.length paperlessCards == 1;
      assert
        (builtins.head paperlessCards)."Paperless-ngx" == {
          href = endpoint.url;
          ping = endpoint.address;
          icon = "paperless-ngx.png";
          description = "Document archiving system";
        };
      pkgs.runCommand "paperless-web-inventory" { } "touch $out";
  };
}
