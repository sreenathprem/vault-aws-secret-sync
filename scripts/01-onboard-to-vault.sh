#!/usr/bin/env bash
# Scene 1 - Bring the secret under Vault governance.
source "$(dirname "$0")/lib.sh"

banner "Scene 1 · Onboard: Vault becomes the source of truth"

say "The platform team has already set up a sync destination for this AWS account (with Terraform)."
say "Note the name template: the AWS secret name is the Vault path, so apps keep the same name."
say "Note the connection: a dedicated IAM user whose static access key can only write prod/* secrets."
run "vault read -format=json sys/sync/destinations/aws-sm/$SYNC_DEST | jq '.data'"

say "Import today's value from AWS into Vault KV v2 (one-time migration)."
run "aws secretsmanager get-secret-value --secret-id '$SECRET_PATH' --query SecretString --output text \\
      | vault kv put -mount=$KV_MOUNT $SECRET_PATH -"

say "Record ownership and classification as metadata on the secret."
run "vault kv metadata put -mount=$KV_MOUNT \\
      -custom-metadata=owner=payments-team \\
      -custom-metadata=classification=confidential \\
      -custom-metadata=imported-from=aws-secrets-manager \\
      $SECRET_PATH"

run "vault kv get -mount=$KV_MOUNT $SECRET_PATH"

ok "Vault now holds the secret, with versioning and an owner. AWS is not managed by Vault yet."
