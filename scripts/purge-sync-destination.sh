#!/usr/bin/env bash
# Called by 'terraform destroy' just before the sync destination is deleted.
#
# Associations are created by the demo scripts, not by Terraform, and Vault refuses
# to delete a destination that still has any. Deleting with purge=true makes Vault
# unsync every associated secret (removing its copy in AWS) and then delete the
# destination. Purging runs in the background, so wait until the destination is gone.
#
# Expects VAULT_ADDR, VAULT_NAMESPACE and SYNC_DEST. The Vault token comes from
# VAULT_TOKEN if set, otherwise from vault_token in TFVARS_FILE (HCP admin tokens
# expire, so it is deliberately not stored in Terraform state).
set -euo pipefail

if [[ -z "${VAULT_TOKEN:-}" && -f "${TFVARS_FILE:-}" ]]; then
  VAULT_TOKEN="$(sed -nE 's/^vault_token[[:space:]]*=[[:space:]]*"([^"]*)".*/\1/p' "$TFVARS_FILE")"
  export VAULT_TOKEN
fi
: "${VAULT_TOKEN:?no Vault token: export VAULT_TOKEN or set vault_token in terraform.tfvars}"

dest_path="sys/sync/destinations/aws-sm/$SYNC_DEST"

# 0 = destination exists, 1 = gone. Any other error (bad token, network) aborts,
# so it is never mistaken for "already gone".
dest_exists() {
  local out
  if out="$(vault read -format=json "$dest_path" 2>&1)"; then
    return 0
  elif [[ "$out" == *"No value found"* ]]; then
    return 1
  fi
  echo "$out" >&2
  exit 1
}

if ! dest_exists; then
  echo "Sync destination $SYNC_DEST is already gone."
  exit 0
fi

echo "Purging sync destination $SYNC_DEST (removes its associations and their AWS copies)..."
vault delete "$dest_path" purge=true >/dev/null

for _ in $(seq 1 60); do
  if ! dest_exists; then
    echo "Sync destination $SYNC_DEST purged."
    exit 0
  fi
  sleep 5
done

echo "Timed out waiting for $SYNC_DEST to be purged." >&2
vault read -format=json "$dest_path" | jq '.data | {purge_initiated_at, purge_error}' >&2 || true
exit 1
