{ ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      # WHY: the ~/Projects migration rewrites git worktree metadata in place;
      # a wrong repair leaves every worktree unusable (phoenix, nch-sny.77).
      checks.migrate-projects-layout =
        pkgs.runCommand "migrate-projects-layout"
          {
            nativeBuildInputs = [
              pkgs.git
              pkgs.procps
              pkgs.shellcheck
            ];
          }
          ''
            shellcheck ${../scripts/migrate-projects-layout.sh} ${../checks/migrate-projects-layout-test.sh}
            bash ${../checks/migrate-projects-layout-test.sh} ${../scripts/migrate-projects-layout.sh}
            touch $out
          '';
    };
}
