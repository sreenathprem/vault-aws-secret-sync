# ---------------------------------------------------------------------------
# HCP Vault Dedicated (Plus tier is required for Secrets Sync)
# ---------------------------------------------------------------------------
variable "vault_addr" {
  description = "Public or private URL of the HCP Vault Dedicated cluster, e.g. https://my-cluster.vault.<id>.aws.hashicorp.cloud:8200"
  type        = string
}

variable "vault_namespace" {
  description = "Vault namespace to build the demo in. HCP Vault Dedicated uses 'admin' as the top-level namespace."
  type        = string
  default     = "admin"
}

variable "vault_token" {
  description = "Vault token with admin rights in vault_namespace (e.g. an HCP admin token)."
  type        = string
  sensitive   = true
}

# ---------------------------------------------------------------------------
# AWS
# ---------------------------------------------------------------------------
variable "aws_region" {
  description = "AWS region of the Secrets Manager the existing applications use."
  type        = string
  default     = "eu-central-1"
}

variable "aws_access_key" {
  description = "AWS access key ID used by Terraform and the demo scripts."
  type        = string
  sensitive   = true
}

variable "aws_secret_key" {
  description = "AWS secret access key used by Terraform and the demo scripts."
  type        = string
  sensitive   = true
}

variable "aws_session_token" {
  description = "AWS session token, only needed if the keys above are temporary (STS/SSO) credentials."
  type        = string
  sensitive   = true
  default     = null
}

# ---------------------------------------------------------------------------
# Demo naming
# ---------------------------------------------------------------------------
variable "name_prefix" {
  description = "Prefix for named resources (IAM users, Vault sync destination, tags)."
  type        = string
  default     = "vault-sync-demo"
}

variable "demo_namespace" {
  description = "Child namespace (under vault_namespace) that holds everything in this demo."
  type        = string
  default     = "vault-sync-demo"
}

variable "kv_mount" {
  description = "Path of the KV v2 mount that becomes the source of truth."
  type        = string
  default     = "kv"
}

variable "secret_path" {
  description = "Secret path in Vault AND secret name in AWS Secrets Manager (kept identical so apps need no change)."
  type        = string
  default     = "prod/payments/db"
}
