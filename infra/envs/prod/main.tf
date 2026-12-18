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

data "aws_caller_identity" "central" {}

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
  source      = "../../modules/ecr"
  providers   = { aws = aws.prod }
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

resource "aws_iam_service_linked_role" "ecs" {
  provider         = aws.prod
  aws_service_name = "ecs.amazonaws.com"
}

resource "time_sleep" "wait_for_ecs_slr" {
  depends_on      = [aws_iam_service_linked_role.ecs]
  create_duration = "30s"
}

locals {
  app_build_role_arn = "arn:aws:iam::${data.aws_caller_identity.central.account_id}:role/curio-app-build-codebuild"
}

module "ecs_web" {
  source      = "../../modules/ecs-web"
  providers   = { aws = aws.prod }
  environment = "prod"
  vpc_cidr    = module.network.vpc_cidr
  vpc_id      = module.network.vpc_id

  alb_security_group_id = module.alb_web.alb_security_group_id
  api_base_url          = "http://${module.ecs_api.api_alb_dns_name}"
  ecs_cluster_arn       = module.ecs_api.ecs_cluster_arn
  image_url             = "601303744610.dkr.ecr.ca-central-1.amazonaws.com/prod-curio-web:266d292"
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
  logout_url            = "https://prod.curio.rrdog.people.aws.dev/signed-out"
  alb_arn               = module.alb_web.alb_arn
}

module "ecs_api" {
  providers           = { aws = aws.prod }
  source              = "../../modules/ecs"
  environment         = "prod"
  api_image_url       = "601303744610.dkr.ecr.ca-central-1.amazonaws.com/prod-curio-api:21a776c"
  region              = "ca-central-1"
  vpc_id              = module.network.vpc_id
  private_subnets_ids = module.network.private_subnet_ids
  vpc_cidr            = module.network.vpc_cidr
  depends_on          = [time_sleep.wait_for_ecs_slr]
  catalog_table_arn   = module.dynamodb.catalog_table_arn
  catalog_table_name  = module.dynamodb.catalog_table_name
  content_bucket_arn  = module.s3-videos.bucket_arn
  content_bucket_name = module.s3-videos.bucket_name
  alb_web_arn         = module.alb_web.alb_arn
  cognito_client_id   = module.cognito.client_id
  aws_region          = "ca-central-1"
  push_role_arn       = local.app_build_role_arn
}

module "observability" {
  source    = "../../modules/observability"
  providers = { aws = aws.prod }

  environment = "prod"
  region      = "ca-central-1"

  web_alb_arn_suffix          = module.alb_web.alb_arn_suffix
  web_target_group_arn_suffix = module.alb_web.target_group_arn_suffix
  api_alb_arn_suffix          = module.ecs_api.api_alb_arn_suffix
  api_target_group_arn_suffix = module.ecs_api.api_target_group_arn_suffix

  ecs_cluster_name       = module.ecs_api.ecs_cluster_name
  web_service_name       = module.ecs_web.service_name
  api_service_name       = module.ecs_api.api_service_name
  dynamodb_table_names   = [module.dynamodb.catalog_table_name, module.dynamodb.progress_table_name]
  catalog_table_name     = module.dynamodb.catalog_table_name
  aurora_instance_ids    = ["dev-curio-0"]
  route53_hosted_zone_id = "Z0209026UGN9PELUYCU3"
  route53_account_id     = data.aws_caller_identity.central.account_id
  email                  = var.email
  api_log_group_name     = module.ecs_api.api_log_group_name
}