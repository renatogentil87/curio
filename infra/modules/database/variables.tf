variable "private_subnet_ids" {
  description = "Private/data subnet IDs for the DB subnet group"
  type        = list(string)
}

variable "environment" {
  description = "the environment - prod, stage or dev"
  type        = string
}