terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.92"
    }
  }
}

# Default provider = central account (CodeBuild runs here, or you locally).
# Used to read SSM. No assume_role.
provider "aws" {
  region = var.region
  # Spring Clean (installed in the central account) deletes untagged resources.
  # This tag exempts everything this provider creates.
  default_tags {
    tags = {
      "auto-delete" = "never"
    }
  }
}

# Account IDs are sensitive -> read from SSM Parameter Store (central account),
# NOT from committed tfvars. Resolved at plan time, so it's valid in provider config.
data "aws_ssm_parameter" "dev_account_id" {
  name = "/shopflow/accounts/dev"
}

# Spoke provider: assume the dev deployer role in the dev account.
provider "aws" {
  alias  = "dev"
  region = var.region
  assume_role {
    role_arn = "arn:aws:iam::${data.aws_ssm_parameter.dev_account_id.value}:role/shopflow-governance-deployer"
  }
}

data "aws_ssm_parameter" "alert-email" {
  name = "/shopflow/config/alert-email"
}