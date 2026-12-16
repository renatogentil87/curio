data "aws_availability_zones" "available" {
  provider = aws.stage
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

module "ecs_web" {
  source      = "../../modules/ecs-web"
  providers   = { aws = aws.stage }
  environment = "stage"
  vpc_cidr    = module.network.vpc_cidr
  vpc_id      = module.network.vpc_id

  alb_security_group_id = module.alb_web.alb_security_group_id
  api_base_url          = "http://${module.ecr.api_alb_dns_name}"
  ecs_cluster_arn       = module.ecr.ecs_cluster_arn
  image_url             = "247961239860.dkr.ecr.ca-central-1.amazonaws.com/stage-curio-web:37c3368"
  private_subnet_ids    = module.network.private_subnet_ids
  region                = "ca-central-1"
  target_group_arn      = module.alb_web.target_group_arn
  desired_count         = 1
  container_port        = 8000
  cpu                   = 256
  memory                = 512
  log_retention_days    = 7
  depends_on            = [module.alb_web]
  client_id             = module.cognito.client_id
  cognito_domain        = "https://${module.cognito.cognito_domain}.auth.ca-central-1.amazoncognito.com"
  logout_url            = "https://dev.curio.rrdog.people.aws.dev/signed-out"
  alb_arn               = module.alb_web.alb_arn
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