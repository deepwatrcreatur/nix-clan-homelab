# WHY: authentik-host moves from nixpkgs' native Authentik to the official
# container (docs/authentik.md). This replays that switch on one machine: the
# native release seeds the database and a blueprint, then the container
# configuration takes over the same PostgreSQL and must migrate it in place.
{ config, inputs, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      live = config.flake.nixosConfigurations.authentik-host.config.services.authentik.container;
      blueprint = appName: ''
        version: 1
        metadata:
          name: Upgrade test
        entries:
          - model: authentik_core.application
            identifiers:
              slug: upgrade-test
            attrs:
              name: ${appName}
      '';
    in
    lib.mkIf (system == "x86_64-linux") {
      checks.authentik-container-upgrade = pkgs.testers.runNixOSTest {
        name = "authentik-container-upgrade";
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
            blueprints.files."upgrade-test.yaml" = blueprint "Upgrade test";
            # WHY: the VM has no network; skip the failing version check.
            settings.AUTHENTIK_DISABLE_UPDATE_CHECK = true;
          };
          specialisation.container.configuration.services.authentik = {
            container = {
              enable = true;
              # The image authentik-host runs.
              inherit (live) image imageFile uid gid upgradeSteps;
            };
            # A changed blueprint, so only the container can have applied it.
            blueprints.files."upgrade-test.yaml" = lib.mkForce (blueprint "Upgrade test (container)");
          };
        };

        testScript = ''
          def sql(query):
              return machine.succeed(f"sudo -u postgres psql -d authentik -Atc \"{query}\"").strip()

          def wait_ready(timeout):
              machine.wait_until_succeeds("curl -sf http://127.0.0.1:9000/-/health/ready/", timeout=timeout)

          machine.wait_for_unit("authentik-server.service")
          wait_ready(600)

          with subtest("native Authentik seeds the database"):
              # Authentik refuses a blueprint whose real path leaves its
              # directory, so the module must copy, not link, the file.
              machine.succeed("test -f /var/lib/authentik/blueprints/upgrade-test.yaml -a ! -L /var/lib/authentik/blueprints/upgrade-test.yaml")
              machine.wait_until_succeeds(
                  "sudo -u postgres psql -d authentik -Atc \"select 1 from authentik_core_application where slug = 'upgrade-test'\" | grep -q 1",
                  timeout=600,
              )
              assert sql("select count(*) from authentik_core_user where username = 'akadmin'") == "1"
              native_migrations = int(sql("select count(*) from django_migrations"))

          with subtest("the container takes over the same database"):
              machine.succeed("/run/current-system/specialisation/container/bin/switch-to-configuration test")
              machine.fail("systemctl is-active authentik-server.service")
              # fleet-deploy fails a deploy that leaves any unit failed.
              assert machine.succeed("systemctl list-units --state=failed --plain --no-legend").strip() == "", machine.succeed("systemctl list-units --state=failed")
              machine.wait_for_unit("podman-authentik-server.service")
              machine.wait_for_unit("podman-authentik-worker.service")
              wait_ready(900)
              # Both containers stay up: "active" alone hides a crash loop.
              machine.wait_until_succeeds("curl -sf http://127.0.0.1:9001/-/health/ready/", timeout=300)
              machine.sleep(30)
              for unit in ["podman-authentik-server", "podman-authentik-worker"]:
                  restarts = machine.succeed(f"systemctl show -P NRestarts {unit}").strip()
                  assert restarts == "0", f"{unit} restarted {restarts} times"
              # Every release line in turn: Authentik refuses to skip one.
              lines = sql("select distinct split_part(version, '.', 1) || '.' || split_part(version, '.', 2) from authentik_version_history").split()
              assert sorted(lines) == sorted(["2025.12", "2026.2", "2026.5", "2026.8", "2026.11"]), lines
              assert int(sql("select count(*) from django_migrations")) > native_migrations
              assert sql("select count(*) from authentik_core_user where username = 'akadmin'") == "1"
              assert sql("select count(*) from authentik_core_application where slug = 'upgrade-test'") == "1"
              # The blueprint keeps its native path (one instance, no duplicate),
              # and the container's worker applies its changed content.
              machine.succeed("podman exec authentik-server test -r /blueprints/upgrade-test.yaml")
              machine.wait_until_succeeds(
                  "sudo -u postgres psql -d authentik -Atc \"select name from authentik_core_application where slug = 'upgrade-test'\" | grep -qx 'Upgrade test (container)'",
                  timeout=600,
              )
              assert sql("select count(*) from authentik_blueprints_blueprintinstance where path = 'upgrade-test.yaml'") == "1"
              assert sql("select status from authentik_blueprints_blueprintinstance where path = 'upgrade-test.yaml'") == "successful"
              # Secrets stay off the command line.
              machine.fail("ps -eo args | grep -v grep | grep -q AUTHENTIK_SECRET_KEY=")
              assert machine.succeed("stat -c %a /var/lib/authentik/secrets/container.env").strip() == "600"

          with subtest("a restart comes back and skips the steps"):
              machine.succeed("systemctl restart authentik-upgrade-steps.service podman-authentik-server.service")
              machine.succeed("journalctl -u authentik-upgrade-steps -n 5 -o cat | grep -q 'database at 2026.11'")
              wait_ready(600)
        '';
      };
    };
}
