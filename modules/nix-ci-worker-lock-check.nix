# emerald deploys through ./nix-ci-worker (modules/deploy.nix), which takes
# this flake's inputs from nix-ci-worker/flake.lock, not from flake.lock.
{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      rootNodes = (lib.importJSON ../flake.lock).nodes;
      workerNodes = (lib.importJSON ../nix-ci-worker/flake.lock).nodes;
      rootInputs = rootNodes.root.inputs;
      # A string names a locked node; a list is a `follows`, which tracks
      # another input and has nothing of its own to compare.
      lockedOf = nodes: ref: if builtins.isString ref then nodes.${ref}.locked or null else null;
      workerInputs = workerNodes.homelab.inputs;
      # A name missing from either side counts too: an input absent from the
      # sub-flake lock is resolved afresh at deploy time, unpinned.
      stale = lib.filter (
        name:
        !(workerInputs ? ${name})
        || !(rootInputs ? ${name})
        || lockedOf workerNodes workerInputs.${name} != lockedOf rootNodes rootInputs.${name}
      ) (lib.unique (builtins.attrNames rootInputs ++ builtins.attrNames workerInputs));
    in
    {
      # INVARIANT: emerald's deployed inputs match flake.lock. Without this,
      # a root `nix flake update` builds and passes CI here while fleet-deploy
      # ships emerald the sub-flake's older pins (fnox lagged 3 commits once).
      checks.nix-ci-worker-lock =
        if stale == [ ] then
          pkgs.runCommand "nix-ci-worker-lock" { } "touch $out"
        else
          throw "nix-ci-worker/flake.lock pins these inputs differently from flake.lock: ${lib.concatStringsSep ", " stale}. Run: nix flake update homelab --flake ./nix-ci-worker";
    };
}
