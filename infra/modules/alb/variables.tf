variable "environment" {
  description = "environment"
  type = string
}

variable "private_subnet_ids" {
  description = "private subnet ids"
  type = list(string)
}

variable "vpc_id" {
  description = "VPC ID"
  type = string
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type = string
}