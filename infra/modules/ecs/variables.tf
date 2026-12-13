variable "environment" {
  description = "Env definition"
  type        = string
}

variable "region" {
  description = "AWS Region"
  type        = string
}

variable "api_image_url" {
  description = "Full ECR image url indicating tag, eg: <acct>.dkr.ecr.<region>.amazonaws.com/dev-curio-api:<sha>"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
}

variable "vpc_id" {
  description = "vpc id"
  type        = string
}

variable "private_subnets_ids" {
  description = "Private Subnet Ids"
  type        = list(string)
}

variable "catalog_table_arn" {
  description = "catalog_table_arn"
  type        = string
}
variable "catalog_table_name" { type = string }

variable "content_bucket_name" {
  description = "content-bucket-name"
  type        = string
}
variable "content_bucket_arn" {
  type = string
}

variable "aws_region" {
  description = "AWS Region"
  type        = string
}

variable "alb_web_arn" {
  description = "alb web arn"
  type        = string
}

variable "cognito_client_id" {
  description = "cognito client id"
  type        = string
}

variable "push_role_arn" {
  description = "ARN of a role in another account (the app pipeline's build role) allowed to push to the API repository. null = no cross-account access."
  type        = string
  default     = null
}
