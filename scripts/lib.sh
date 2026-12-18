# Shared helpers for the demo scripts. Sourced, not executed.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.demo.env"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Missing $ENV_FILE - run 'terraform apply' in terraform/ first." >&2
  exit 1
fi
# shellcheck disable=SC1090
source "$ENV_FILE"
[[ -z "${AWS_SESSION_TOKEN:-}" ]] && unset AWS_SESSION_TOKEN

for bin in vault aws jq; do
  command -v "$bin" >/dev/null || { echo "'$bin' is required but not installed." >&2; exit 1; }
done

# DEMO_PAUSE=0 runs every step without waiting for Enter (useful for rehearsals).
DEMO_PAUSE="${DEMO_PAUSE:-1}"

BOLD=$'\e[1m'; DIM=$'\e[2m'; CYAN=$'\e[36m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'; RED=$'\e[31m'; RESET=$'\e[0m'

banner() {
  echo
  echo "${BOLD}${CYAN}════════════════════════════════════════════════════════════════════${RESET}"
  echo "${BOLD}${CYAN}  $*${RESET}"
  echo "${BOLD}${CYAN}════════════════════════════════════════════════════════════════════${RESET}"
}

say()  { echo; echo "${YELLOW}▸ $*${RESET}"; }
ok()   { echo "${GREEN}✔ $*${RESET}"; }
warn() { echo "${RED}✖ $*${RESET}"; }

pause() {
  if [[ "$DEMO_PAUSE" != "0" ]]; then
    read -r -p "${DIM}  [Enter]${RESET}" _ </dev/tty
  fi
}

# Show a command, wait for Enter, then run it. Use for every step the audience should see.
run() {
  echo
  echo "${BOLD}\$ $*${RESET}"
  pause
  eval "$@"
}

# Same as run, but a failure is the expected outcome (e.g. "permission denied").
run_expect_fail() {
  echo
  echo "${BOLD}\$ $*${RESET}"
  pause
  if eval "$@"; then
    warn "Expected this to be denied, but it succeeded."
  else
    ok "Denied, as expected."
  fi
}

# --- Secrets Sync helpers ---------------------------------------------------

ASSOC_PATH="sys/sync/destinations/aws-sm/${SYNC_DEST}/associations"

# Prints "<sync_status> <updated_at>" for our secret, or "NONE -" if not associated.
assoc_state() {
  vault read -format=json "$ASSOC_PATH" 2>/dev/null | jq -r --arg s "$SECRET_PATH" '
    [ (.data.associated_secrets // {}) | to_entries[] | .value | select(.secret_name == $s) ] as $a
    | if ($a | length) == 0 then "NONE -" else "\($a[0].sync_status) \($a[0].updated_at)" end' \
    || echo "NONE -"
}

# Wait until the association reports SYNCED with an updated_at different from $1.
# Returns 1 on error status or timeout.
wait_for_sync() {
  local previous="${1:--}" timeout="${2:-90}" state status updated
  echo -n "${DIM}  waiting for Vault to sync to AWS${RESET}"
  for ((i = 0; i < timeout; i += 2)); do
    state="$(assoc_state)"; status="${state%% *}"; updated="${state#* }"
    if [[ "$status" == "SYNCED" && "$updated" != "$previous" ]]; then
      echo; ok "Synced to AWS Secrets Manager (status=$status, at $updated)"; return 0
    fi
    if [[ "$status" == *ERROR* ]]; then
      echo; warn "Sync status: $status"; return 1
    fi
    echo -n "."; sleep 2
  done
  echo; warn "Timed out waiting for sync (last state: $state)"; return 1
}

show_assoc() {
  vault read -format=json "$ASSOC_PATH" | jq '.data.associated_secrets'
}

# --- AWS helpers --------------------------------------------------------------

aws_secret_exists() {
  aws secretsmanager describe-secret --secret-id "$SECRET_PATH" >/dev/null 2>&1
}

# Run a command as the application's AWS identity instead of the operator's.
as_app() {
  env -u AWS_SESSION_TOKEN \
    AWS_ACCESS_KEY_ID="$APP_AWS_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$APP_AWS_SECRET_ACCESS_KEY" \
    ${APP_AWS_SESSION_TOKEN:+AWS_SESSION_TOKEN="$APP_AWS_SESSION_TOKEN"} "$@"
}

show_aws_secret() {
  aws secretsmanager describe-secret --secret-id "$SECRET_PATH" --output json \
    | jq '{Name, ARN, Description, LastChangedDate, DeletedDate, Tags, VersionIdsToStages}'
}

# Wait until the secret is fully gone from AWS (force-deletes are asynchronous).
wait_for_aws_absent() {
  echo -n "${DIM}  waiting for AWS to finish deleting${RESET}"
  for ((i = 0; i < 60; i += 2)); do
    aws_secret_exists || { echo; ok "Secret '$SECRET_PATH' no longer exists in AWS"; return 0; }
    echo -n "."; sleep 2
  done
  echo; warn "Secret still present after 60s"; return 1
}

# --- Vault helpers --------------------------------------------------------------

# Mint a short-lived token that carries only the given team policy.
team_token() {
  vault token create -policy="$1" -ttl=30m -field=token
}

mask() {
  local v="$1"
  echo "${v:0:3}$(printf '%*s' $((${#v} - 3)) '' | tr ' ' '*')"
}
