# Static type checking for operator Python scripts under scripts/ (nch-sny.55).
{ ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      # WHY: checks every Python script under scripts/ with mypy (checking
      # untyped function bodies, redundant casts, and unused ignores) without
      # requiring third-party runtime packages to be installed in the sandbox.
      checks.scripts-mypy =
        pkgs.runCommand "scripts-mypy"
          {
            nativeBuildInputs = [
              (pkgs.python3.withPackages (ps: [
                ps.mypy
                ps.types-requests
              ]))
            ];
          }
          ''
            python3 -m mypy \
              --no-incremental \
              --cache-dir=/dev/null \
              --check-untyped-defs \
              --warn-redundant-casts \
              --warn-unused-ignores \
              --ignore-missing-imports \
              ${../scripts}/*.py
            touch "$out"
          '';
    };
}
