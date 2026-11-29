# nix-clan-homelab

The homelab's NixOS fleet, managed with [Clan](https://clan.lol) and composed
from [den](https://github.com/denful/den) aspects.

Status: **migration in progress**. Unified remains authoritative for hosts
whose migration beads are still open; migrated hosts are composed and deployed
from this repository. See [`docs/plan.md`](docs/plan.md) for the migration
order and current host notes. The work queue lives on the `beads-queue` branch
(`beads-q ready`).
[`docs/architecture.md`](docs/architecture.md) explains the goals, why the
repo builds on Clan, den and beads, and which gaps it fills itself.
[`docs/inventory.md`](docs/inventory.md) maps host metadata to its readers.

## Keep flake inputs for offline work

On an operator machine, run `nix build .#flake-inputs --out-link ./result-flake-inputs`
while online. The output links to each distinct locked source, including
transitive inputs and non-flake inputs such as the Unified inventory snapshot.
Keep the output link to protect those sources from Nix garbage collection.
Rebuild the link after a lockfile update to retain the new pins. Remove the
link when those pins no longer need to be kept.

This retains source trees for offline evaluation of the checkout. Offline
builds also need their build dependencies or prebuilt closures in the store.
