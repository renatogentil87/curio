variable "environment" {
  description = "Env definition"
  type = string
}

variable "region" {
  description = "AWS Region"
  type = "string"
}

variable "api_image_url" {
  description = "Full ECR image url indicating tag, eg: <acct>.dkr.ecr.<region>.amazonaws.com/dev-curio-api:<sha>"
  type = string
}