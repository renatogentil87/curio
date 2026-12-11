terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_cognito_user_pool" "curio_pool" {
  name = "${var.environment}-curio-user-pool"
  admin_create_user_config {
    allow_admin_create_user_only = true
  }
}

resource "aws_cognito_user_pool_client" "curio-client" {
  name                                 = "${var.environment}-curio-client"
  user_pool_id                         = aws_cognito_user_pool.curio_pool.id
  generate_secret                      = true
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid"]
  supported_identity_providers         = ["COGNITO"]
  callback_urls                        = ["https://${var.environment}.curio.rrdog.people.aws.dev/oauth2/idpresponse"]
  logout_urls                          = ["https://${var.environment}.curio.rrdog.people.aws.dev/signed-out"]
}

resource "aws_cognito_user_pool_domain" "curio-domain" {
  domain       = "${var.environment}-curio-domain"
  user_pool_id = aws_cognito_user_pool.curio_pool.id
}

locals {
  roles = ["learner", "instructor", "manager", "admin"]
}
resource "aws_cognito_user_group" "curio-user-group" {
  for_each     = toset(local.roles)
  name         = each.value
  user_pool_id = aws_cognito_user_pool.curio_pool.id
  description  = "Managed by Terraform"
}

