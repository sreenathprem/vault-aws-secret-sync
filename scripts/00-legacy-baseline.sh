#!/usr/bin/env bash
# Scene 0 - Today: a secret created by hand in AWS Secrets Manager, read by an app.
source "$(dirname "$0")/lib.sh"

banner "Scene 0 · Today: the app reads its DB credentials from AWS Secrets Manager"

if aws_secret_exists; then
  say "The legacy secret '$SECRET_PATH' already exists in AWS - nothing to create."
else
  say "Creating the secret the way it is managed today: by hand, in the AWS console/CLI."
  LEGACY_JSON="$(jq -cn --arg p "$(openssl rand -base64 18)" \
    '{username: "payments_app", password: $p, host: "payments-db.internal.example", port: 5432, dbname: "payments"}')"
  run "aws secretsmanager create-secret --name '$SECRET_PATH' \\
        --description 'Payments DB credentials (managed manually)' \\
        --secret-string \"\$LEGACY_JSON\" --output json | jq '{Name, ARN}'"
fi

say "What AWS knows about it: no owner, no Vault, no central policy."
run show_aws_secret

say "Start the existing application in a second terminal:   ./app/run.sh"
say "It reads '$SECRET_PATH' with plain boto3 - it has never heard of Vault, and it will not be changed."
