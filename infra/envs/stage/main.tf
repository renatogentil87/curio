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