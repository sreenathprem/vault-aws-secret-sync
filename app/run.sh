#!/usr/bin/env bash
# Starts the existing application with ITS OWN AWS identity (read-only on its secret).
# This wrapper plays the role of the deployment environment (EC2 role, ECS task role, ...).
set -euo pipefail
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(dirname "$APP_DIR")"

[[ -f "$ROOT_DIR/.demo.env" ]] || { echo "Missing .demo.env - run 'terraform apply' in terraform/ first." >&2; exit 1; }
# shellcheck disable=SC1091
source "$ROOT_DIR/.demo.env"

if [[ ! -x "$APP_DIR/.venv/bin/python" ]]; then
  echo "Creating virtualenv and installing boto3 (first run only)..."
  python3 -m venv "$APP_DIR/.venv"
  "$APP_DIR/.venv/bin/pip" install --quiet -r "$APP_DIR/requirements.txt"
fi

export AWS_ACCESS_KEY_ID="$APP_AWS_ACCESS_KEY_ID"
export AWS_SECRET_ACCESS_KEY="$APP_AWS_SECRET_ACCESS_KEY"
if [[ -n "${APP_AWS_SESSION_TOKEN:-}" ]]; then export AWS_SESSION_TOKEN="$APP_AWS_SESSION_TOKEN"; else unset AWS_SESSION_TOKEN; fi
export SECRET_NAME="$SECRET_PATH"

# Vault credentials are deliberately NOT passed to the app.
unset VAULT_ADDR VAULT_TOKEN VAULT_NAMESPACE

exec "$APP_DIR/.venv/bin/python" "$APP_DIR/legacy_app.py"
