# Authentik on authentik-host

Authentik is the homelab's identity provider: Authentik forward auth guards
Caddy's `status`, `homelab` and `iventoy` names, and Paperless and Buildbot
log in through OIDC. It runs on `authentik-host` (an unprivileged
Incus container on quartz, [quartz.md](quartz.md#containers-from-pve-rog-nch-sny127)).

## Why the official container

Since 2026-12 the server and worker run from Authentik's official image
(`ghcr.io/goauthentik/server`) under Podman, through
`services.authentik.container` in
[nix-authentik](https://github.com/deepwatrcreatur/nix-authentik). Before
that they ran from nixpkgs' package. nixpkgs 26.05 ships 2025.12.6, and
even nixpkgs master trailed upstream by two releases. For the service that
guards every other login, that lag in security releases weighed more than
staying native. The container is also the deployment upstream builds and
tests.

What stays Nix-managed:

- PostgreSQL on the host. The containers connect over the mounted
  `/run/postgresql` socket as the `authentik` user (uid 995, gid 994, pinned
  in `modules/aspects/service-authentik.nix`), so peer authentication needs
  no database password.
- The secret key and bootstrap password. Clan vars and the module write them
  to `/var/lib/authentik/secrets/container.env` (mode 0600). They never
  appear on a command line.
- Blueprints. The module renders them as before and mounts each at
  `/blueprints/<file>`, the path it had natively, so the existing blueprint
  instances keep matching. The image brings its own system blueprints.
- The image itself. `dockerTools.pullImage` pins it by digest in the Nix
  store, so a boot or a rollback needs no registry.

Redis is gone: Authentik 2025.10 and later keep cache and tasks in
PostgreSQL. There is no `authentik-migrate` unit; the server applies
migrations when it starts.

## One release line at a time

Authentik refuses to skip a release line. Started on a 2025.12 database,
2026.11 stops with "Major version skips are not allowed" before it migrates
anything. To jump further than one line, list the lines in between in
`container.upgradeSteps` (`version`, `image` and `imageFile` for each).
`authentik-upgrade-steps.service` then runs before the server and takes the
database through every step it has not passed yet. The move from native
2025.12.6 to 2026.11 was done this way on 2026-12-27 (commit `03ca601`
has the steps and their test). They were removed afterwards; remove any new
ones once the host runs the target release.

A dump from before that date needs the same steps again. Borg backups of
`authentik-host` started later, so all of them are on 2026.11 or newer.

`checks.authentik-container` starts the image `authentik-host` runs on an empty
database and verifies that it becomes ready, applies a blueprint, and survives
a restart. It does not test a release upgrade: when `upgradeSteps` is needed
again, bring back the test from that commit.

## Upgrading

1. Read the release notes for every version between the running one and the
   target. Authentik's upgrade notes list breaking changes and required
   manual steps. Move one release line at a time, or list the lines in
   between as `upgradeSteps` (previous section).
2. Get the multi-arch index digest and the Nix hash:

   ```sh
   nix run nixpkgs#skopeo -- inspect docker://ghcr.io/goauthentik/server:<version> | jq -r .Digest
   nix run nixpkgs#nix-prefetch-docker -- --image-name ghcr.io/goauthentik/server \
     --image-digest <digest> --final-image-tag <version> --os linux --arch amd64
   ```

3. Update `image`, `imageDigest`, `hash` and `finalImageTag` together in
   `modules/aspects/service-authentik.nix`, build
   `checks.x86_64-linux.authentik-container`, and open a PR.
4. Before deploying, back up the database (next section).

## Backup before a deploy that changes the version

Authentik's migrations cannot be undone, and an older release refuses a
newer schema. Take a dump first:

```sh
ssh authentik-host 'sudo -u postgres pg_dump -Fc authentik' > authentik-$(date +%F).dump
```

## Rollback

- **Before the new version has started:** revert the PR and deploy.
- **After it has migrated the database:** stop both containers
  (`systemctl stop podman-authentik-worker podman-authentik-server`),
  restore the dump with
  `sudo -u postgres pg_restore --clean --if-exists -d authentik < dump`,
  then deploy the previous configuration. Logins, sessions and changes made
  since the dump are lost.
