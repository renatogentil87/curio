variable "environment" {
  description = "dev, stage or prod. Used in names and tags."
  type        = string
}

variable "vpc_id" {
  description = "VPC for the ALB, its security group and the target group."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR. ALB egress to the targets is limited to it."
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnets (one per AZ) for the internet-facing ALB."
  type        = list(string)
}

variable "target_port" {
  description = "Port the web tasks listen on."
  type        = number
}

variable "certificate_arn" {
  description = "ISSUED ACM certificate in this account and region, for the HTTPS listener."
  type        = string
}

variable "deletion_protection" {
  description = "Block deleting the ALB. false in dev, true in prod."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days to keep ALB access logs in S3."
  type        = number
  default     = 30
}


variable "pool_domain" {
  description = "Cognito pool domain"
  type        = string
}

variable "pool_client_id" {
  description = "pool client id"
  type        = string
}

variable "cognito_user_pool" {
  description = "cognito user pool"
  type        = string
}

variable "allowed_ingress_cidrs" {
  description = "CIDRs allowed to reach the ALB on 80/443. No default: an empty or open list must be a deliberate choice."
  type        = list(string)
}