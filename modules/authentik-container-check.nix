# Runs the Authentik image authentik-host runs, from an empty database: it must
# become ready, apply a blueprint, and survive a restart and a changed blueprint
# (docs/authentik.md).
{ config, inputs, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      live = config.flake.nixosConfigurations.authentik-host.config.services.authentik.container;
      blueprint = appName: ''
        version: 1
        metadata:
          name: Container test
        entries:
          - model: authentik_core.application
            identifiers:
              slug: container-test
            attrs:
              name: ${appName}
      '';
    in
    lib.mkIf (system == "x86_64-linux") {
      checks.authentik-container = pkgs.testers.runNixOSTest {
        name = "authentik-container";
        globalTimeout = 3600;

        nodes.machine = {
          imports = [ inputs.nix-authentik.nixosModules.default ];
          virtualisation = {
            memorySize = 4096;
            cores = 2;
            diskSize = 16384;
          };
          users.users.authentik.uid = 995;
          users.groups.authentik.gid = 994;
          environment.systemPackages = [ pkgs.curl ];
          services.authentik = {
            enable = true;
            domain = "auth.example.test";
            blueprints.files."container-test.yaml" = blueprint "Container test";
            # WHY: the VM has no network; skip the failing version check.
            settings.AUTHENTIK_DISABLE_UPDATE_CHECK = true;
            container = {
              enable = true;
              # The image authentik-host runs.
              inherit (live) image imageFile uid gid;
            };
          };
          # A changed blueprint on the same database.
          specialisation.changed.configuration.services.authentik.blueprints.files."container-test.yaml" =
            lib.mkForce (blueprint "Container test (changed)");
        };

        testScript = ''
          def sql(query):
              return machine.succeed(f"sudo -u postgres psql -d authentik -Atc \"{query}\"").strip()

          def wait_sql(query, expected):
              machine.wait_until_succeeds(
                  f"sudo -u postgres psql -d authentik -Atc \"{query}\" | grep -qx '{expected}'",
                  timeout=600,
              )

          def wait_ready():
              for port in [9000, 9001]:
                  machine.wait_until_succeeds(f"curl -sf http://127.0.0.1:{port}/-/health/ready/", timeout=900)

          name = "select name from authentik_core_application where slug = 'container-test'"

          with subtest("the container sets up an empty database"):
              machine.wait_for_unit("podman-authentik-server.service")
              machine.wait_for_unit("podman-authentik-worker.service")
              wait_ready()
              # Both containers stay up: "active" alone hides a crash loop.
              machine.sleep(30)
              for unit in ["podman-authentik-server", "podman-authentik-worker"]:
                  restarts = machine.succeed(f"systemctl show -P NRestarts {unit}").strip()
                  assert restarts == "0", f"{unit} restarted {restarts} times"
              assert sql("select count(*) from authentik_core_user where username = 'akadmin'") == "1"

          with subtest("the worker applies the blueprint"):
              # Authentik refuses a blueprint whose real path leaves its
              # directory, so the module must copy, not link, the file.
              machine.succeed("test -f /var/lib/authentik/blueprints/container-test.yaml -a ! -L /var/lib/authentik/blueprints/container-test.yaml")
              machine.succeed("podman exec authentik-server test -r /blueprints/container-test.yaml")
              wait_sql(name, "Container test")

          with subtest("secrets stay off the command line"):
              machine.fail("ps -eo args | grep -v grep | grep -q AUTHENTIK_SECRET_KEY=")
              assert machine.succeed("stat -c %a /var/lib/authentik/secrets/container.env").strip() == "600"

          with subtest("a switch and a restart keep the data"):
              migrations = sql("select count(*) from django_migrations")
              machine.succeed("/run/current-system/specialisation/changed/bin/switch-to-configuration test")
              # fleet-deploy fails a deploy that leaves any unit failed.
              failed = machine.succeed("systemctl list-units --state=failed --plain --no-legend").strip()
              assert failed == "", failed
              machine.succeed("systemctl restart podman-authentik-server.service podman-authentik-worker.service")
              wait_ready()
              wait_sql(name, "Container test (changed)")
              assert sql("select count(*) from django_migrations") == migrations
              assert sql("select count(*) from authentik_blueprints_blueprintinstance where path = 'container-test.yaml'") == "1"
              assert sql("select status from authentik_blueprints_blueprintinstance where path = 'container-test.yaml'") == "successful"
        '';
      };
    };
}
