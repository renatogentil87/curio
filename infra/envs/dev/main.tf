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

module "ecr"{
  providers = {aws = aws.dev}
  source = "../../modules/ecs"
  environment = "dev"
  api_image_url = "758373995758.dkr.ecr.ca-central-1.amazonaws.com/dev-curio-api:f1a345e"
  region = "ca-central-1"
}

module "alb" {
  providers = {aws = aws.dev}
  source = "../../modules/alb"
  environment = "dev"
  vpc_id = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
}