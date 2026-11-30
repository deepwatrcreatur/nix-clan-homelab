#!/usr/bin/env bash
# Sign an SSH host key with the Clan SSH CA and optionally deploy to the target host.
# Usage:
#   sign-host-certificate.sh <hostname> [ssh_target]
#
# Examples:
#   sign-host-certificate.sh pve-rog root@10.10.11.53
#   sign-host-certificate.sh pve-strix root@10.10.11.57

set -euo pipefail

HOST="${1:-}"
TARGET="${2:-}"
DOMAIN="${CLAN_DOMAIN:-deepwatercreature.com}"

if [ -z "$HOST" ]; then
  echo "Usage: $0 <hostname> [ssh_target]" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
chmod 0700 "$tmpdir"

echo "Fetching CA private key via clan-admin..."
SOPS_AGE_KEY="$(ssh-to-age -private-key -i "${CLAN_ADMIN_SSH_KEY:-$HOME/.ssh/id_ed25519}")"
export SOPS_AGE_KEY
clan vars get emerald openssh-ca/id_ed25519 --flake "$REPO_ROOT" > "$tmpdir/ca"
chmod 0600 "$tmpdir/ca"

CA_PUB=$(clan vars get emerald openssh-ca/id_ed25519.pub --flake "$REPO_ROOT" 2>/dev/null || true)
if [ -z "$CA_PUB" ] && [ -f "$REPO_ROOT/vars/shared/openssh-ca/id_ed25519.pub/value" ]; then
  CA_PUB=$(cat "$REPO_ROOT/vars/shared/openssh-ca/id_ed25519.pub/value")
fi

PUBKEY="$tmpdir/${HOST}.pub"
if [ -n "$TARGET" ]; then
  echo "Fetching host public key from $TARGET..."
  scp "$TARGET:/etc/ssh/ssh_host_ed25519_key.pub" "$PUBKEY"
elif [ -f "$REPO_ROOT/keys/legacy-hosts/${HOST}-host-ed25519.pub" ]; then
  echo "Using existing public key from keys/legacy-hosts/${HOST}-host-ed25519.pub..."
  cp "$REPO_ROOT/keys/legacy-hosts/${HOST}-host-ed25519.pub" "$PUBKEY"
else
  echo "Error: target not specified and $REPO_ROOT/keys/legacy-hosts/${HOST}-host-ed25519.pub not found" >&2
  exit 1
fi

CERT="$tmpdir/${HOST}.pub" # ssh-keygen produces ${PUBKEY}-cert.pub
echo "Signing host key for ${HOST}.${DOMAIN},${HOST}..."
ssh-keygen -s "$tmpdir/ca" -h -I "$HOST" -n "${HOST}.${DOMAIN},${HOST}" "$PUBKEY"

mkdir -p "$REPO_ROOT/keys/legacy-hosts"
cp "$tmpdir/${HOST}-cert.pub" "$REPO_ROOT/keys/legacy-hosts/${HOST}-host-ed25519-cert.pub"
echo "Saved certificate to keys/legacy-hosts/${HOST}-host-ed25519-cert.pub"

if [ -n "$TARGET" ]; then
  echo "Deploying certificate to $TARGET..."
  scp "$tmpdir/${HOST}-cert.pub" "$TARGET:/etc/ssh/ssh_host_ed25519_key-cert.pub"
  ssh "$TARGET" "chmod 0644 /etc/ssh/ssh_host_ed25519_key-cert.pub"

  echo "Configuring sshd on $TARGET..."
  ssh "$TARGET" "echo 'HostCertificate /etc/ssh/ssh_host_ed25519_key-cert.pub' > /etc/ssh/sshd_config.d/99-ca-host-cert.conf"

  if [ -n "$CA_PUB" ]; then
    echo "Configuring @cert-authority in /etc/ssh/ssh_known_hosts on $TARGET..."
    ssh "$TARGET" "echo '@cert-authority *.${DOMAIN} ${CA_PUB}' > /etc/ssh/ssh_known_hosts && chmod 0644 /etc/ssh/ssh_known_hosts"
  fi

  echo "Testing sshd configuration on $TARGET..."
  ssh "$TARGET" "sshd -t"

  echo "Reloading ssh service on $TARGET..."
  ssh "$TARGET" "systemctl reload ssh || systemctl reload sshd"

  echo "Successfully configured and verified CA host certificate on $TARGET!"
fi
