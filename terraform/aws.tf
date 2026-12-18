# ---------------------------------------------------------------------------
# AWS side: Vault Secrets Sync authenticates with the static access key of a
# dedicated IAM user created here. That identity can only write secrets under
# "prod/*", and the app gets its own read-only identity.
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  demo_namespace_fq = "${var.vault_namespace}/${var.demo_namespace}"

  secret_arn_base = "arn:${data.aws_partition.current.partition}:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret"
  # Vault may only manage secrets under the top-level prefix of secret_path (e.g. "prod/*").
  vault_managed_arn = "${local.secret_arn_base}:${split("/", var.secret_path)[0]}/*"
  # The app may only read its own secret. The trailing "-*" matches the random suffix AWS appends to ARNs.
  app_secret_arn = "${local.secret_arn_base}:${var.secret_path}-*"

  # What the Vault sync identity may do.
  vault_sync_permissions = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageVaultSyncedSecrets"
        Effect = "Allow"
        Action = [
          "secretsmanager:CreateSecret",
          "secretsmanager:UpdateSecret",
          "secretsmanager:PutSecretValue",
          "secretsmanager:DeleteSecret",
          "secretsmanager:DescribeSecret",
          "secretsmanager:GetSecretValue",
          "secretsmanager:ListSecretVersionIds",
          "secretsmanager:TagResource",
          "secretsmanager:UntagResource",
        ]
        Resource = local.vault_managed_arn
      },
      {
        Sid      = "ListSecrets"
        Effect   = "Allow"
        Action   = ["secretsmanager:ListSecrets"]
        Resource = "*"
      },
    ]
  })
}

# ---------------------------------------------------------------------------
# A dedicated IAM user for Vault Secrets Sync.
# This is the ONLY identity that should ever write these secrets.
# ---------------------------------------------------------------------------
resource "aws_iam_user" "vault_sync" {
  name = "${var.name_prefix}-vault-secrets-sync"
}

resource "aws_iam_user_policy" "vault_sync" {
  name   = "vault-secrets-sync"
  user   = aws_iam_user.vault_sync.name
  policy = local.vault_sync_permissions
}

resource "aws_iam_access_key" "vault_sync" {
  user = aws_iam_user.vault_sync.name
}

# ---------------------------------------------------------------------------
# The existing ("legacy") application's own identity: read-only, one secret.
# ---------------------------------------------------------------------------
resource "aws_iam_user" "app" {
  name = "${var.name_prefix}-payments-app"
}

resource "aws_iam_user_policy" "app" {
  name = "read-payments-db-secret"
  user = aws_iam_user.app.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "ReadOwnSecretOnly"
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      Resource = local.app_secret_arn
    }]
  })
}

resource "aws_iam_access_key" "app" {
  user = aws_iam_user.app.name
}

# IAM changes (new keys, policies) take a few seconds to reach STS.
resource "time_sleep" "iam_propagation" {
  create_duration = "15s"
  depends_on = [
    aws_iam_user_policy.vault_sync,
    aws_iam_access_key.vault_sync,
    aws_iam_user_policy.app,
    aws_iam_access_key.app,
  ]
}
