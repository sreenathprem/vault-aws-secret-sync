#!/usr/bin/env bash
# Activates the Secrets Sync feature (one-time, per cluster). Idempotent.
# Called by Terraform (terraform_data.activate_secrets_sync); can also be run by hand
# with VAULT_ADDR / VAULT_NAMESPACE / VAULT_TOKEN set.
set -uo pipefail

if vault read -format=json sys/activation-flags 2>/dev/null \
  | jq -e '(.data.activated // []) | index("secrets-sync")' >/dev/null; then
  echo "Secrets Sync is already activated."
  exit 0
fi

if vault write -f sys/activation-flags/secrets-sync/activate; then
  echo "Secrets Sync activated."
else
  # Do not fail the apply here: on some HCP setups the flag is managed outside the
  # admin namespace. If it is really not active, creating the destination will fail
  # with a clear error.
  echo "WARNING: could not activate Secrets Sync from namespace '${VAULT_NAMESPACE:-root}'." >&2
  echo "         Check the cluster is on the HCP Vault Dedicated Plus tier." >&2
fi
