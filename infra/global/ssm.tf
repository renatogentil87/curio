# ssm.tf
#
# Seed values read from SSM Parameter Store in the central account.
# These parameters are created by hand, outside Terraform, on purpose: they hold
# account IDs and the org ID, which must not live in this public repo. Reading
# them here means CodeBuild can plan this stack without the gitignored tfvars.
#
# Same scheme as infra/cicd/main.tf and infra/envs/*/providers.tf.
# These data sources use the default (central) provider.

data "aws_ssm_parameter" "dev_account_id" {
  name = "/shopflow/accounts/dev"
}

data "aws_ssm_parameter" "stage_account_id" {
  name = "/shopflow/accounts/stage"
}

data "aws_ssm_parameter" "prod_account_id" {
  name = "/shopflow/accounts/prod"
}

# The org ID scopes the central event bus policy (central-alerting.tf).
data "aws_ssm_parameter" "organization_id" {
  name = var.organization_id_param_name
}

locals {
  # Deploy role assumed in each spoke. Created by infra/bootstrap.
  spoke_deploy_role_arns = {
    dev   = "arn:aws:iam::${data.aws_ssm_parameter.dev_account_id.value}:role/${var.deployer_role_name}"
    stage = "arn:aws:iam::${data.aws_ssm_parameter.stage_account_id.value}:role/${var.deployer_role_name}"
    prod  = "arn:aws:iam::${data.aws_ssm_parameter.prod_account_id.value}:role/${var.deployer_role_name}"
  }

  organization_id = data.aws_ssm_parameter.organization_id.value
}
