"""
The "existing application".

It reads its database credentials from AWS Secrets Manager the way many apps do
today: plain boto3, the default AWS credential chain, and a secret name from its
config. It knows nothing about Vault, and nothing in this file changes during the
demo.

It polls every few seconds (like a credential cache with a short TTL) so the
audience can watch rotations arrive live.
"""

import hashlib
import json
import os
import time
from datetime import datetime

import boto3
from botocore.exceptions import BotoCoreError, ClientError

SECRET_NAME = os.environ.get("SECRET_NAME", "prod/payments/db")
POLL_SECONDS = int(os.environ.get("POLL_SECONDS", "5"))

GREEN, YELLOW, RED, DIM, BOLD, RESET = "\033[32m", "\033[33m", "\033[31m", "\033[2m", "\033[1m", "\033[0m"


def fingerprint(value: str) -> str:
    """A short, non-reversible tag for the password, so changes are visible without showing it."""
    return hashlib.sha256(value.encode()).hexdigest()[:8]


def mask(value: str) -> str:
    return value[:3] + "*" * max(len(value) - 3, 0)


def main() -> None:
    client = boto3.client("secretsmanager")
    print(f"{BOLD}payments-service{RESET} · reading '{SECRET_NAME}' from AWS Secrets Manager every {POLL_SECONDS}s")
    print(f"{DIM}(plain boto3, default AWS credential chain, no Vault SDK, no Vault config){RESET}\n")

    last_fp, last_arn, cached = None, None, None
    while True:
        now = datetime.now().strftime("%H:%M:%S")
        try:
            resp = client.get_secret_value(SecretId=SECRET_NAME)
            creds = json.loads(resp["SecretString"])
            cached = creds
            fp = fingerprint(creds["password"])
            line = (
                f"{now}  connect {creds['username']}@{creds['host']}:{creds.get('port')}/{creds.get('dbname')}"
                f"  password={mask(creds['password'])}  fp={fp}  version={resp['VersionId'][:8]}"
            )
            if last_fp is not None and fp != last_fp:
                print(f"{GREEN}{BOLD}{line}  <-- new credentials picked up{RESET}")
            else:
                print(line)
            if last_arn is not None and resp["ARN"] != last_arn:
                print(f"{YELLOW}{now}  note: secret ARN changed to {resp['ARN']} (lookup by name keeps working){RESET}")
            last_fp, last_arn = fp, resp["ARN"]
        except (ClientError, BotoCoreError) as err:
            code = getattr(err, "response", {}).get("Error", {}).get("Code", type(err).__name__)
            fallback = "serving cached credentials" if cached else "no credentials available"
            print(f"{RED}{now}  cannot read secret: {code} ({fallback}){RESET}")
        time.sleep(POLL_SECONDS)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
