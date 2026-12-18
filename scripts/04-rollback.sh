#!/usr/bin/env bash
# Scene 4 - A rotation went wrong: roll back in Vault, AWS follows.
source "$(dirname "$0")/lib.sh"

banner "Scene 4 · Lifecycle: roll back a bad rotation in one command"

PAYMENTS_TOKEN="$(team_token payments-team)"
export VAULT_TOKEN="$PAYMENTS_TOKEN"

CURRENT="$(vault kv metadata get -mount="$KV_MOUNT" -format=json "$SECRET_PATH" | jq -r '.data.current_version')"
TARGET=$((CURRENT - 1))
if (( TARGET < 1 )); then
  warn "Only one version exists - run 03-rotate.sh first."; exit 1
fi

say "Version history in Vault (current version: $CURRENT)."
run "vault kv metadata get -mount=$KV_MOUNT -format=json $SECRET_PATH \\
      | jq '.data.versions | to_entries | map({version: .key, created_time: .value.created_time})'"

before="$(assoc_state)"; before="${before#* }"

say "Roll back to version $TARGET. Vault writes it as a new version, so the history stays intact."
run "vault kv rollback -mount=$KV_MOUNT -version=$TARGET $SECRET_PATH"

wait_for_sync "$before"

ok "Check the app terminal: the fingerprint is back to the value it had at version $TARGET."
