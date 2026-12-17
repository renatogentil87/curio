data "aws_availability_zones" "available" {
  provider = aws.stage
  state    = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}
data "aws_caller_identity" "central" {}
locals {
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)
}

module "network" {
  source               = "../../modules/network"
  providers            = { aws = aws.stage }
  environment          = "stage"
  vpc_cidr             = var.vpc_cidr
  azs                  = local.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "database" {
  source                     = "../../modules/database"
  providers                  = { aws = aws.stage }
  environment                = "stage"
  vpc_id                     = module.network.vpc_id
  private_subnet_ids         = module.network.private_subnet_ids
  allowed_security_group_ids = []
}

module "dynamodb" {
  providers   = { aws = aws.stage }
  source      = "../../modules/dynamodb"
  environment = "stage"
}

module "s3-videos" {
  providers   = { aws = aws.stage }
  source      = "../../modules/s3"
  environment = "stage"
}

module "ecr" {
  source = "../../modules/ecr"
  providers = { aws = aws.stage }
  environment = "stage"
  service     = "web"
}

module "ecr_api" {
  source = "../../modules/ecr"
  providers = { aws = aws.stage }
  environment = "stage"
  service     = "api"
}

module "cognito" {
  providers   = { aws = aws.stage }
  source      = "../../modules/cognito"
  environment = "stage"
}

module "alb_web" {
  source                = "../../modules/alb"
  providers             = { aws = aws.stage }
  certificate_arn       = data.aws_acm_certificate.web.arn
  environment           = "stage"
  vpc_id                = module.network.vpc_id
  vpc_cidr              = module.network.vpc_cidr
  public_subnet_ids     = module.network.public_subnet_ids
  target_port           = 8000
  allowed_ingress_cidrs = ["0.0.0.0/0"]
  cognito_user_pool     = module.cognito.cognito_user_pool
  pool_client_id        = module.cognito.client_id
  pool_domain           = module.cognito.cognito_domain
}

data "aws_acm_certificate" "web" {
  provider    = aws.stage
  domain      = "stage.curio.rrdog.people.aws.dev"
  statuses    = ["ISSUED"]
  most_recent = true
}
