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
  source      = "../../modules/ecr"
  providers   = { aws = aws.stage }
  environment = "stage"
  service     = "web"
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

module "ecs_web" {
  source      = "../../modules/ecs-web"
  providers   = { aws = aws.stage }
  environment = "stage"
  vpc_cidr    = module.network.vpc_cidr
  vpc_id      = module.network.vpc_id

  alb_security_group_id = module.alb_web.alb_security_group_id
  api_base_url          = "http://${module.ecs_api.api_alb_dns_name}"
  ecs_cluster_arn       = module.ecs_api.ecs_cluster_arn
  image_url             = "247961239860.dkr.ecr.ca-central-1.amazonaws.com/stage-curio-web:475c8c9"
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

module "ecs_api" {
  providers           = { aws = aws.stage }
  source              = "../../modules/ecs"
  environment         = "stage"
  api_image_url       = "247961239860.dkr.ecr.ca-central-1.amazonaws.com/stage-curio-api:475c8c9"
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

# The stage API repository was first created by a separate modules/ecr call
# (module.ecr_api), which has been removed. modules/ecs creates the API
# repository itself, with the same name, so these blocks hand the existing
# repository and its lifecycle policy to module.ecs_api instead of destroying
# and recreating them. The repository holds the stage API images.
moved {
  from = module.ecr_api.aws_ecr_repository.this
  to   = module.ecs_api.aws_ecr_repository.api-curio
}

moved {
  from = module.ecr_api.aws_ecr_lifecycle_policy.this
  to   = module.ecs_api.aws_ecr_lifecycle_policy.api
}

resource "aws_iam_service_linked_role" "ecs" {
  provider         = aws.stage
  aws_service_name = "ecs.amazonaws.com"
}

resource "time_sleep" "wait_for_ecs_slr" {
  depends_on      = [aws_iam_service_linked_role.ecs]
  create_duration = "30s"
}

locals {
  app_build_role_arn = "arn:aws:iam::${data.aws_caller_identity.central.account_id}:role/curio-app-build-codebuild"
}