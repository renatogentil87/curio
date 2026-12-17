data "aws_availability_zones" "available" {
  provider = aws.prod
  state    = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, var.az_count)
}

module "network" {
  source               = "../../modules/network"
  providers            = { aws = aws.prod }
  environment          = "prod"
  vpc_cidr             = var.vpc_cidr
  azs                  = local.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "dynamodb" {
  providers   = { aws = aws.prod }
  source      = "../../modules/dynamodb"
  environment = "prod"
}

module "s3-videos" {
  providers   = { aws = aws.prod }
  source      = "../../modules/s3"
  environment = "prod"
}

module "ecr" {
  source = "../../modules/ecr"
  providers = { aws = aws.prod }
  environment = "prod"
  service     = "web"
}

module "cognito" {
  providers   = { aws = aws.prod }
  source      = "../../modules/cognito"
  environment = "prod"
}

module "alb_web" {
  source                = "../../modules/alb"
  providers             = { aws = aws.prod }
  certificate_arn       = data.aws_acm_certificate.web.arn
  environment           = "prod"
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
  provider    = aws.prod
  domain      = "prod.curio.rrdog.people.aws.dev"
  statuses    = ["ISSUED"]
  most_recent = true
}