data "aws_availability_zones" "available" {
  provider = aws.dev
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
  providers            = { aws = aws.dev }
  environment          = "dev"
  vpc_cidr             = var.vpc_cidr
  azs                  = local.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "database" {
  source                     = "../../modules/database"
  providers                  = { aws = aws.dev }
  environment                = "dev"
  vpc_id                     = module.network.vpc_id
  private_subnet_ids         = module.network.private_subnet_ids
  allowed_security_group_ids = ["sg-081b654b614c191a5"]
}

module "dynamodb" {
  providers   = { aws = aws.dev }
  source      = "../../modules/dynamodb"
  environment = "dev"
}

module "ecr" {
  providers           = { aws = aws.dev }
  source              = "../../modules/ecs"
  environment         = "dev"
  api_image_url       = "758373995758.dkr.ecr.ca-central-1.amazonaws.com/dev-curio-api:800c90a"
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

resource "aws_iam_service_linked_role" "ecs" {
  provider         = aws.dev
  aws_service_name = "ecs.amazonaws.com"
}

resource "time_sleep" "wait_for_ecs_slr" {
  depends_on      = [aws_iam_service_linked_role.ecs]
  create_duration = "30s"
}

module "s3-videos" {
  providers   = { aws = aws.dev }
  source      = "../../modules/s3"
  environment = "dev"
}

module "web_app_frontend_ecr" {
  source        = "../../modules/ecr"
  providers     = { aws = aws.dev }
  environment   = "dev"
  service       = "web"
  push_role_arn = local.app_build_role_arn
}

# The app pipeline's build role lives in the central account (infra/cicd,
# app-pipeline.tf). The default provider here is the central account, so this
# returns its ID. The name must match aws_iam_role.app_build_codebuild.
data "aws_caller_identity" "central" {}

locals {
  app_build_role_arn = "arn:aws:iam::${data.aws_caller_identity.central.account_id}:role/curio-app-build-codebuild"
}

data "aws_acm_certificate" "web" {
  provider    = aws.dev
  domain      = "dev.curio.rrdog.people.aws.dev"
  statuses    = ["ISSUED"]
  most_recent = true
}

# Who may reach the public ALB. Kept out of the public repo: the value is a
# comma-separated list of CIDRs in an SSM String parameter in the central account,
# created by hand. insecure_value is the non-sensitive attribute for String
# parameters, which for_each in the module needs.
data "aws_ssm_parameter" "web_allowed_cidrs" {
  name = "/shopflow/config/web-allowed-cidrs"
}

# Address for alarm emails. Kept in SSM (central account, created by hand)
# because the repo is public.
data "aws_ssm_parameter" "alert_email" {
  name = "/shopflow/config/alert-email"
}

module "alb_web" {
  source                = "../../modules/alb"
  providers             = { aws = aws.dev }
  certificate_arn       = data.aws_acm_certificate.web.arn
  environment           = "dev"
  vpc_id                = module.network.vpc_id
  vpc_cidr              = module.network.vpc_cidr
  public_subnet_ids     = module.network.public_subnet_ids
  target_port           = 8000
  allowed_ingress_cidrs = ["0.0.0.0/0"]
  cognito_user_pool     = module.cognito.cognito_user_pool
  pool_client_id        = module.cognito.client_id
  pool_domain           = module.cognito.cognito_domain
}

module "ecs_web" {
  source      = "../../modules/ecs-web"
  providers   = { aws = aws.dev }
  environment = "dev"
  vpc_cidr    = module.network.vpc_cidr
  vpc_id      = module.network.vpc_id

  alb_security_group_id = module.alb_web.alb_security_group_id
  api_base_url          = "http://${module.ecr.api_alb_dns_name}"
  ecs_cluster_arn       = module.ecr.ecs_cluster_arn
  image_url             = "758373995758.dkr.ecr.ca-central-1.amazonaws.com/dev-curio-web:800c90a"
  private_subnet_ids    = module.network.private_subnet_ids
  region                = "ca-central-1"
  target_group_arn      = module.alb_web.target_group_arn
  desired_count         = 2
  container_port        = 8000
  cpu                   = 256
  memory                = 512
  log_retention_days    = 30
  depends_on            = [module.alb_web]
  client_id             = module.cognito.client_id
  cognito_domain        = "https://${module.cognito.cognito_domain}.auth.ca-central-1.amazoncognito.com"
  logout_url            = "https://dev.curio.rrdog.people.aws.dev/signed-out"
  alb_arn               = module.alb_web.alb_arn
}

module "cognito" {
  providers   = { aws = aws.dev }
  source      = "../../modules/cognito"
  environment = "dev"
}

module "observability" {
  source    = "../../modules/observability"
  providers = { aws = aws.dev }

  environment = "dev"
  region      = "ca-central-1"

  web_alb_arn_suffix          = module.alb_web.alb_arn_suffix
  web_target_group_arn_suffix = module.alb_web.target_group_arn_suffix
  api_alb_arn_suffix          = module.ecr.api_alb_arn_suffix
  api_target_group_arn_suffix = module.ecr.api_target_group_arn_suffix

  ecs_cluster_name       = module.ecr.ecs_cluster_name
  web_service_name       = module.ecs_web.service_name
  api_service_name       = module.ecr.api_service_name
  dynamodb_table_names   = ["dev-course-catalog", "dev-user-progress"]
  aurora_instance_ids    = ["dev-curio-0"]
  route53_hosted_zone_id = "Z0209026UGN9PELUYCU3"
  route53_account_id     = data.aws_caller_identity.central.account_id
  email                  = data.aws_ssm_parameter.alert_email.insecure_value
}
