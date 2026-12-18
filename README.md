# Demo: Vault Secrets Sync → AWS Secrets Manager

**Use case:** Existing applications read secrets from AWS Secrets Manager and must keep doing so
with **no code or config changes**, while secrets get central governance, protection and
lifecycle management.

**Answer:** HCP Vault becomes the source of truth. **Secrets Sync** pushes every change into AWS
Secrets Manager under the **same secret name**, so AWS becomes a Vault-managed copy.
Vault authenticates to AWS with the static access key of a dedicated IAM user, created by Terraform,
that can only write `prod/*`.

```
 Teams / CI ──► HCP Vault (KV v2) ──── Secrets Sync ────► AWS Secrets Manager ──► existing app (unchanged)
                 │ policies per team        │             │ same name, same JSON
                 │ versions, rollback       │             │ tagged managed-by=hashicorp-vault
                 │ audit log                │
                                            └─ static access key of a dedicated IAM user (write prod/* only)
```

## What's in here

| Path | Purpose |
|---|---|
| `terraform/` | The platform-team setup: a demo namespace, KV v2 mount, team policies, password policy, the **AWS sync destination**, the Vault sync identity and the app's read-only identity (`aws.tf`) |
| `terraform/policies/` | The Vault policy documents: `payments-team` and `orders-team` ACL policies (templates) and the `payments-db` password policy |
| `iam/demo-operator-policy.json` | Least-privilege AWS policy for the IAM user that runs Terraform, the scripts and the app |
| `app/` | The "existing application": plain boto3, polls `prod/payments/db` every 5 s. It is never changed. |
| `scripts/00-05` | One script per demo scene. Each command is shown, then runs when you press Enter |
| `scripts/99-cleanup.sh` | Resets the demo back to scene 0 |

## Prerequisites

- **HCP Vault Dedicated, Plus tier** (Secrets Sync is not available on lower tiers), with an admin token
- AWS credentials for an account where you can use Secrets Manager and create IAM users.
  [iam/demo-operator-policy.json](iam/demo-operator-policy.json) is a least-privilege policy for this.
- Local tools: `terraform` ≥ 1.6, `vault` CLI, `aws` CLI v2, `jq`, `python3`, `openssl`

## Setup (once, about 1 minute)

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # fill in Vault URL/namespace/token, AWS keys
terraform init
terraform apply
```

`terraform apply` will:
1. activate the Secrets Sync feature on the cluster (idempotent)
2. create the child namespace `admin/vault-sync-demo`; everything in Vault below lives there
3. create the KV v2 mount `kv`, the `payments-team` and `orders-team` policies and the `payments-db` password policy
4. create the app's read-only IAM user `vault-sync-demo-payments-app`, which can read only `prod/payments/db`
5. create the AWS identity Vault syncs with: the IAM user `vault-sync-demo-vault-secrets-sync` and its access key,
   which can write `prod/*` only
6. create the sync destination `vault-sync-demo-aws-sm`, with granularity `secret-path` and name template `{{ .SecretPath }}`
7. write `.demo.env` (git-ignored, mode 0600) for the scripts and the app

## Running the demo

Use two terminals side by side:

| Terminal 1: the app | Terminal 2: the presenter |
|---|---|
| `./app/run.sh` (start it after scene 0) | `./scripts/00-legacy-baseline.sh` … `05-decommission.sh` |

Press **Enter** to run each command. For a rehearsal with no pauses, use `DEMO_PAUSE=0 ./scripts/0X-….sh`.
Between runs, reset with `./scripts/99-cleanup.sh`.

### Talk track

**Scene 0: today** (`00-legacy-baseline.sh`)
The payments service gets its DB credentials from AWS Secrets Manager. The secret was created by hand.
Ask the audience: who owns it, who changed it last, what's the rotation policy? Start `./app/run.sh`
and point out that it's plain boto3, with no Vault SDK and no Vault config.

**Scene 1: onboard** (`01-onboard-to-vault.sh`)
The platform team has registered this AWS account as a **sync destination**, once and in Terraform.
Point out that Vault's IAM user can only write `prod/*`. The
name template `{{ .SecretPath }}` means the Vault path `prod/payments/db` becomes the AWS name
`prod/payments/db`. Granularity `secret-path` stores the whole secret as one JSON object, which is
the shape the app already parses. The current value is imported into Vault, and ownership and
classification are recorded as metadata.

**Scene 2: cutover** (`02-cutover.sh`)
One API call associates the Vault secret with the destination. Vault now owns the AWS secret and tags
it `managed-by=hashicorp-vault`. **The app terminal keeps running throughout.**

**Scene 3: rotate** (`03-rotate.sh`)
Acting as the payments team, change the password to a new value in Vault. Within seconds AWS shows a new `AWSCURRENT` version, and the app terminal prints
`<-- new credentials picked up`. There's no ticket, no console change and no redeploy.

**Scene 4: roll back** (`04-rollback.sh`)
If a rotation breaks something, one command restores the previous version. AWS follows, and the app
fingerprint goes back to the old value. The rollback itself becomes a new version, so the history stays complete.

**Scene 5: decommission** (`05-decommission.sh`)
Removing the association makes Vault delete its copy in AWS, so no orphaned credentials are left behind.
The secret and its full history stay in Vault for audit.

## Questions to expect

- **"Do we have to touch the apps?"** Not if they look secrets up by **name**. If an app is pinned to the
  full **ARN**, check that: a secret Vault re-creates gets a new random ARN suffix (scene 2 shows this when it happens).
- **"Can Vault take over secrets that already exist?"** `02-cutover.sh` (`CUTOVER_MODE=auto`) first tries to
  sync onto the existing secret. If Vault refuses to overwrite a secret it didn't create, the script
  retires the hand-made secret and Vault re-creates it under the same name. The outage lasts a few
  seconds, and apps that cache the secret don't notice it.
- **"What if someone edits the secret directly in AWS?"** Sync is one-way, Vault → AWS. Prevent direct edits
  with IAM, so that only the Vault sync identity can write `prod/*`, ideally enforced with an SCP. The next
  change in Vault overwrites any manual edit.
- **"Which secrets can be synced?"** KV v2 secrets. Dynamic secrets, such as database credentials generated
  per request, are consumed straight from Vault, not synced.
- **"Does Vault store AWS keys?"** Yes: the destination holds the access key of a dedicated IAM user that can
  only write `prod/*`. Vault stores it encrypted and never returns it on read. Rotate it by issuing a new
  key and updating the destination (in this demo, `terraform apply -replace=aws_iam_access_key.vault_sync`).
- **"Multiple accounts and regions?"** Create one destination per account and region, each with its own
  IAM user. `replica_regions` can also replicate a secret to other regions.
- **"At scale?"** Destinations and associations are Terraform resources
  (`vault_secrets_sync_aws_destination`, `vault_secrets_sync_association`), so onboarding a secret can be a pull request.

## Security notes

This is a demo, not a production reference. Before reusing it:

- **Credentials stay local.** `terraform.tfvars` and the generated `.demo.env` hold real credentials and are
  git-ignored. Terraform state also contains the IAM access keys in plain text, so keep `terraform.tfstate`
  out of version control too, or use a remote backend with encryption.
- **Static keys.** Vault syncs with a long-lived IAM access key. It can only write `prod/*`, but you should
  still rotate it regularly.
- **Demo values.** The scripts generate random passwords at run time. Hostnames such as
  `payments-db.internal.example` are placeholders.

## Teardown

```bash
./scripts/99-cleanup.sh               # removes associations, the AWS secret and the KV secret
(cd terraform && terraform destroy)   # removes the namespace, destination and IAM users
```

If you skip the cleanup script, `terraform destroy` still works: before it deletes the sync destination it
runs [scripts/purge-sync-destination.sh](scripts/purge-sync-destination.sh). That script deletes the
destination with `purge=true`, so Vault removes any associations the scenes left behind, and their AWS copies.
Without this step Vault refuses with "sync destination still contains associations". The script needs a
valid Vault token: it uses `VAULT_TOKEN` if set, otherwise `vault_token` from `terraform.tfvars`.

## License

[MIT](LICENSE)
