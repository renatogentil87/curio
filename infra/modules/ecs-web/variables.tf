# Inputs for the web tier service. Everything shared (cluster, ALB, network) is
# created by another module and passed in from the root stack (envs/<env>).

variable "environment" {
  description = "dev, stage or prod. Used in names and tags."
  type        = string
}

variable "region" {
  description = "Region for the awslogs log driver."
  type        = string
}

# ---------- Network (from module.network) ----------
variable "vpc_id" {
  description = "VPC for the web task security group."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR. Web tasks may reach the internal API ALB on 80 inside it."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets for the web tasks. They are never directly reachable."
  type        = list(string)
}

# ---------- Cluster (from module.ecr, the existing ECS module) ----------
variable "ecs_cluster_arn" {
  description = "Existing ECS cluster the web service joins. This module does not create a cluster."
  type        = string
}

# ---------- Public ALB (from module.alb_web) ----------
variable "target_group_arn" {
  description = "Web target group. ECS registers each task IP here."
  type        = string
}

variable "alb_security_group_id" {
  description = "Public ALB security group. Only it may reach the tasks on container_port."
  type        = string
}

# ---------- Container ----------
variable "image_url" {
  description = "Full ECR image URI with tag, e.g. <acct>.dkr.ecr.<region>.amazonaws.com/dev-curio-web:<sha>."
  type        = string
}

variable "api_base_url" {
  description = "Internal API address, including the scheme, e.g. http://<internal ALB DNS>. Becomes API_BASE_URL."
  type        = string
}

variable "container_port" {
  description = "Port uvicorn listens on. Must match the target group port."
  type        = number
  default     = 8000
}

variable "cpu" {
  description = "Task CPU units. 256 is the smallest Fargate size."
  type        = number
  default     = 256
}

variable "memory" {
  description = "Task memory in MiB. 512 is the smallest valid with 256 CPU."
  type        = number
  default     = 512
}

variable "desired_count" {
  description = "Number of web tasks to run."
  type        = number
  default     = 1
}

variable "log_retention_days" {
  description = "Days to keep container logs in CloudWatch."
  type        = number
  default     = 7
}

variable "cognito_domain" {
  description = "cognito domain for logout users"
  type        = string
}
variable "client_id" {
  description = "client id"
  type        = string
}
variable "logout_url" {
  description = "logout url"
  type        = string
}

variable "alb_arn" {
  description = "alb arn"
  type        = string
}