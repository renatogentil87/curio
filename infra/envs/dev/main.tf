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
  source = "../../modules/database"
  providers = { aws = aws.dev}
  environment = "dev"
  vpc_id = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  allowed_security_group_ids = ["sg-081b654b614c191a5"]
}

module "dynamodb" {
  providers = {aws = aws.dev }
  source   = "../../modules/dynamodb"
  environment = "dev"
}

module "ecr" {
  providers = { aws = aws.dev }
  source              = "../../modules/ecs"
  environment         = "dev"
  api_image_url       = "758373995758.dkr.ecr.ca-central-1.amazonaws.com/dev-curio-api:fb1d49a"
  region              = "ca-central-1"
  vpc_id              = module.network.vpc_id
  private_subnets_ids = module.network.private_subnet_ids
  vpc_cidr            = module.network.vpc_cidr
  depends_on = [time_sleep.wait_for_ecs_slr]
  catalog_table_arn  = module.dynamodb.catalog_table_arn
  catalog_table_name = module.dynamodb.catalog_table_name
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
  providers = { aws = aws.dev }
  source = "../../modules/s3"
  environment = "dev"
}

module "web_app_frontend_ecr" {
  source   = "../../modules/ecr"
  providers = {aws = aws.dev}
  environment = "dev"
  service = "web"
}

data "aws_acm_certificate" "web" {
  provider = aws.dev
  domain = "dev.curio.rrdog.people.aws.dev"
  statuses = ["ISSUED"]
  most_recent = true
}

module "alb_web" {
  source   = "../../modules/alb"
  providers = {aws = aws.dev}
  certificate_arn = data.aws_acm_certificate.web.arn
  environment = "dev"
  vpc_id = module.network.vpc_id
  vpc_cidr = module.network.vpc_cidr
  public_subnet_ids = module.network.public_subnet_ids
  target_port = 8000
}