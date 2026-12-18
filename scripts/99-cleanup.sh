#!/usr/bin/env bash
# Remove everything the scenes created, so 'terraform destroy' can run cleanly.
# Run it again any time to reset the demo back to Scene 0.
DEMO_PAUSE=0
source "$(dirname "$0")/lib.sh"

banner "Cleanup"

# A destination with associations cannot be deleted, so remove every association first.
vault read -format=json "$ASSOC_PATH" 2>/dev/null \
  | jq -r '(.data.associated_secrets // {}) | to_entries[] | .value | "\(.mount) \(.secret_name)"' \
  | sort -u | while read -r mount name; do
      # The association lists the mount accessor; the API expects the mount path.
      vault write "$ASSOC_PATH/remove" mount="$KV_MOUNT" secret_name="$name" >/dev/null \
        && ok "Removed association $KV_MOUNT/$name"
    done || true

if aws_secret_exists; then
  aws secretsmanager delete-secret --secret-id "$SECRET_PATH" --force-delete-without-recovery >/dev/null
  wait_for_aws_absent || true
fi

vault kv metadata delete -mount="$KV_MOUNT" "$SECRET_PATH" >/dev/null 2>&1 && ok "Deleted $KV_MOUNT/$SECRET_PATH from Vault"

echo
ok "Demo reset. To remove the infrastructure too:  (cd terraform && terraform destroy)"
