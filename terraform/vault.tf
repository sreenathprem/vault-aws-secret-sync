locals {
  # "prod/payments/db" -> "prod/payments": the payments team owns everything below it.
  secret_dir       = join("/", slice(split("/", var.secret_path), 0, length(split("/", var.secret_path)) - 1))
  sync_destination = "${var.name_prefix}-aws-sm"
  password_policy  = "payments-db"
}

# ---------------------------------------------------------------------------
# Secrets Sync is activated once per cluster. There is no Terraform resource for
# the activation flag, so a small idempotent script does it.
# ---------------------------------------------------------------------------
resource "terraform_data" "activate_secrets_sync" {
  input = var.vault_addr

  provisioner "local-exec" {
    command = "${path.module}/../scripts/activate-secrets-sync.sh"
    environment = {
      VAULT_ADDR      = var.vault_addr
      VAULT_NAMESPACE = var.vault_namespace
      VAULT_TOKEN     = var.vault_token
    }
  }
}

# ---------------------------------------------------------------------------
# A dedicated namespace keeps the demo isolated.
# Every resource below lives in it.
# ---------------------------------------------------------------------------
resource "vault_namespace" "demo" {
  path = var.demo_namespace
}

# ---------------------------------------------------------------------------
# Source of truth: KV v2 (the only secrets engine Secrets Sync reads from)
# ---------------------------------------------------------------------------
resource "vault_mount" "kv" {
  namespace   = vault_namespace.demo.path
  path        = var.kv_mount
  type        = "kv"
  options     = { version = "2" }
  description = "Source of truth for secrets synced to AWS Secrets Manager"
}

resource "vault_kv_secret_backend_v2" "kv" {
  namespace    = vault_namespace.demo.path
  mount        = vault_mount.kv.path
  max_versions = 20
}

# Central password rules: every rotated DB password meets the same standard.
resource "vault_password_policy" "payments_db" {
  namespace = vault_namespace.demo.path
  name      = local.password_policy
  policy    = file("${path.module}/policies/payments-db-password.hcl")
}

# ---------------------------------------------------------------------------
# The sync destination: owned by the platform team, not by app teams.
# Vault uses the static access key of the dedicated IAM user (aws.tf).
# ---------------------------------------------------------------------------
resource "vault_secrets_sync_aws_destination" "aws_sm" {
  namespace = vault_namespace.demo.path
  name      = local.sync_destination
  region    = var.aws_region

  access_key_id     = aws_iam_access_key.vault_sync.id
  secret_access_key = aws_iam_access_key.vault_sync.secret

  # One AWS secret per Vault secret, value = the KV data as a JSON object.
  # This is the shape the existing apps already parse.
  granularity = "secret-path"

  # Keep the AWS secret name identical to the Vault path: apps need no change.
  secret_name_template = "{{ .SecretPath }}"

  custom_tags = {
    "managed-by"   = "hashicorp-vault"
    "vault-source" = "${local.demo_namespace_fq}/${var.kv_mount}"
    "demo"         = var.name_prefix
  }

  depends_on = [
    terraform_data.activate_secrets_sync,
    time_sleep.iam_propagation,
  ]
}

# On destroy, purge the destination before Terraform deletes it. The demo scripts
# create associations outside Terraform, and Vault will not delete a destination
# that still has any ("sync destination still contains associations").
# Depending on the KV mount too makes the purge run while the mount still exists.
resource "terraform_data" "purge_sync_destination" {
  input = {
    vault_addr  = var.vault_addr
    namespace   = local.demo_namespace_fq
    destination = vault_secrets_sync_aws_destination.aws_sm.name
    tfvars_file = abspath("${path.module}/terraform.tfvars")
  }

  provisioner "local-exec" {
    when    = destroy
    command = "${path.module}/../scripts/purge-sync-destination.sh"
    environment = {
      VAULT_ADDR      = self.input.vault_addr
      VAULT_NAMESPACE = self.input.namespace
      SYNC_DEST       = self.input.destination
      TFVARS_FILE     = self.input.tfvars_file
    }
  }

  depends_on = [vault_mount.kv]
}

# ---------------------------------------------------------------------------
# Governance: who may change which secrets (policy documents in ./policies)
# ---------------------------------------------------------------------------
resource "vault_policy" "payments_team" {
  namespace = vault_namespace.demo.path
  name      = "payments-team"
  policy = templatefile("${path.module}/policies/payments-team.hcl.tftpl", {
    kv_mount         = var.kv_mount
    secret_dir       = local.secret_dir
    password_policy  = local.password_policy
    sync_destination = local.sync_destination
  })
}

resource "vault_policy" "orders_team" {
  namespace = vault_namespace.demo.path
  name      = "orders-team"
  policy = templatefile("${path.module}/policies/orders-team.hcl.tftpl", {
    kv_mount = var.kv_mount
  })
}
