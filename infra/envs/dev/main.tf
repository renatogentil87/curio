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
  private_subnet_ids         = module.network.private_subnet_ids
  providers                  = { aws = aws.dev }
  environment                = "dev"
  vpc_id                     = module.network.vpc_id
  allowed_security_group_ids = []
}