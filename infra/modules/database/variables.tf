variable "private_subnet_ids" {
  description = "Private/data subnet IDs for the DB subnet group"
  type        = list(string)
}

variable "environment" {
  description = "the environment - prod, stage or dev"
  type        = string
}

variable "vpc_id" {
  description = "VPC id of the db"
  type        = string
}

variable "allowed_security_group_ids" {
  description = "SG IDs allowed to reach Aurora on 5432 (app tier, bastion). Empty = no ingress."
  type        = list(string)
  default     = []
}