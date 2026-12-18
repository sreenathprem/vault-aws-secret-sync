#!/usr/bin/env bash
# Scene 2 - Hand ownership of the AWS secret to Vault. The app is not touched.
#
# CUTOVER_MODE=auto      (default) try to sync onto the existing AWS secret first; if Vault
#                        refuses to take over a secret it did not create, retire the
#                        hand-made secret and let Vault re-create it under the same name.
# CUTOVER_MODE=recreate  go straight to retire-and-re-create.
source "$(dirname "$0")/lib.sh"
CUTOVER_MODE="${CUTOVER_MODE:-auto}"

banner "Scene 2 · Cutover: Vault takes over the AWS secret, the app is not touched"

associate() {
  run "vault write $ASSOC_PATH/set mount=$KV_MOUNT secret_name=$SECRET_PATH"
}

retire_and_recreate() {
  say "Retire the hand-made secret. Vault re-creates it with the SAME name within seconds."
  say "Apps that look the secret up by name keep working. Only the ARN suffix changes."
  run "aws secretsmanager delete-secret --secret-id '$SECRET_PATH' --force-delete-without-recovery --output json | jq '{Name, DeletionDate}'"
  wait_for_aws_absent
  # AWS can keep the name reserved for a few seconds after the delete completes.
  sleep 5
  local before; before="$(assoc_state)"; before="${before#* }"
  associate
  wait_for_sync "$before"
}

before="$(assoc_state)"; before="${before#* }"

if [[ "$CUTOVER_MODE" == "auto" ]]; then
  say "Associate the Vault secret with the AWS destination."
  associate
  if ! wait_for_sync "$before" 45; then
    say "Vault does not take over a secret it did not create. That is a safety feature."
    run show_assoc
    run "vault write $ASSOC_PATH/remove mount=$KV_MOUNT secret_name=$SECRET_PATH"
    retire_and_recreate
  fi
else
  if aws_secret_exists; then retire_and_recreate; else
    associate; wait_for_sync "$before"
  fi
fi

say "Vault's view: the association and its sync status."
run show_assoc

say "AWS's view: same name, now tagged as managed by Vault."
run show_aws_secret

ok "Cutover complete. Check the app terminal: it kept reading the same secret name, with no change to its code or config."
