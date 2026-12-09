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

variable "allowed_ingress_cidrs" {
  description = "CIDRs allowed to reach the ALB on 80/443. No default: an empty or open list must be a deliberate choice."
  type        = list(string)

  validation {
    condition     = length(var.allowed_ingress_cidrs) > 0
    error_message = "allowed_ingress_cidrs must contain at least one CIDR."
  }

  validation {
    condition     = !contains(var.allowed_ingress_cidrs, "0.0.0.0/0")
    error_message = "0.0.0.0/0 is not allowed until the listener authenticates requests (Cognito)."
  }

  validation {
    condition     = alltrue([for c in var.allowed_ingress_cidrs : can(cidrhost(c, 0))])
    error_message = "Each entry must be a valid IPv4 CIDR, e.g. 203.0.113.10/32."
  }
}