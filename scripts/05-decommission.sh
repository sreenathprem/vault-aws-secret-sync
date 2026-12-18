#!/usr/bin/env bash
# Scene 5 - End of life: un-sync, and Vault removes the copy in AWS.
source "$(dirname "$0")/lib.sh"

banner "Scene 5 · Lifecycle: decommission, with no orphaned copies left in AWS"

say "The payments DB is being retired. The platform team removes the sync association."
run "vault write $ASSOC_PATH/remove mount=$KV_MOUNT secret_name=$SECRET_PATH"

say "Vault deletes the copy it manages in AWS Secrets Manager."
echo -n "${DIM}  checking AWS${RESET}"
for ((i = 0; i < 60; i += 2)); do
  if ! aws_secret_exists; then echo; ok "Gone from AWS."; break; fi
  if [[ "$(aws secretsmanager describe-secret --secret-id "$SECRET_PATH" --query DeletedDate --output text 2>/dev/null)" != "None" ]]; then
    echo; ok "Scheduled for deletion in AWS:"; show_aws_secret; break
  fi
  echo -n "."; sleep 2
done

say "The secret and its full history stay in Vault, for audit or to restore."
run "vault kv metadata get -mount=$KV_MOUNT $SECRET_PATH"

ok "The app terminal now shows errors: the secret was removed on purpose, and the app has to be retired or moved."
