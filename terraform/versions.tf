terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = ">= 4.2"
    }
    local = {
      source  = "hashicorp/local"
      version = ">= 2.4"
    }
    time = {
      source  = "hashicorp/time"
      version = ">= 0.11"
    }
  }
}

provider "aws" {
  region     = var.aws_region
  access_key = var.aws_access_key
  secret_key = var.aws_secret_key
  token      = var.aws_session_token

  default_tags {
    tags = {
      demo       = var.name_prefix
      managed-by = "terraform"
    }
  }
}

provider "vault" {
  address   = var.vault_addr
  namespace = var.vault_namespace
  token     = var.vault_token

  # Use the HCP admin token directly instead of minting a short-lived child token.
  skip_child_token = true
}
