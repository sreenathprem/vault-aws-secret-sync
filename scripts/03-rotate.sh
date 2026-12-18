#!/usr/bin/env bash
# Scene 3 - Rotate in Vault, and AWS + the app follow automatically.
source "$(dirname "$0")/lib.sh"

banner "Scene 3 · Lifecycle: rotate in Vault, AWS follows, the app picks it up"

PAYMENTS_TOKEN="$(team_token payments-team)"
export VAULT_TOKEN="$PAYMENTS_TOKEN"
ok "Acting as the payments team (least-privilege token)."

before="$(assoc_state)"; before="${before#* }"

NEW_DB_PASSWORD="$(openssl rand -base64 18)"

say "Rotate: change the password to a new, randomly generated value. Only the changed field is written (a patch), and Vault creates a new version."
run "vault kv patch -mount=$KV_MOUNT $SECRET_PATH password=\"\$NEW_DB_PASSWORD\""

wait_for_sync "$before"

say "AWS now has a new version (AWSCURRENT), and the previous one is kept as AWSPREVIOUS."
run "aws secretsmanager list-secret-version-ids --secret-id '$SECRET_PATH' --output json \\
      | jq '[.Versions[] | {VersionId, VersionStages, CreatedDate}]'"

ok "Check the app terminal: the password fingerprint changed, with no deploy or restart."
