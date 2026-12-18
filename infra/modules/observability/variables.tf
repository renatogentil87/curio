variable "environment" {
  description = "dev, stage or prod. Used in the dashboard name."
  type        = string
}

variable "region" {
  description = "Region the metrics are in."
  type        = string
}

# ALB metrics use the ARN suffix as their dimension value, e.g.
# app/dev-curio-web/0123456789abcdef and targetgroup/dev-curio-web/0123456789abcdef.
variable "web_alb_arn_suffix" {
  description = "ARN suffix of the public (web) ALB."
  type        = string
}

variable "web_target_group_arn_suffix" {
  description = "ARN suffix of the web target group (the web ECS tasks)."
  type        = string
}

variable "api_alb_arn_suffix" {
  description = "ARN suffix of the internal (API) ALB."
  type        = string
}

variable "api_target_group_arn_suffix" {
  description = "ARN suffix of the API target group (the API ECS tasks)."
  type        = string
}

# ECS metrics use the cluster and service names.
variable "ecs_cluster_name" {
  description = "ECS cluster name."
  type        = string
}

variable "web_service_name" {
  description = "ECS service name of the web tier."
  type        = string
}

variable "api_service_name" {
  description = "ECS service name of the API tier."
  type        = string
}

# ---------------------------------------------------------------------------
# Data tier and DNS. All optional: an empty list or null leaves that section
# off the dashboard, so callers can add them one at a time.
# ---------------------------------------------------------------------------
variable "dynamodb_table_names" {
  description = "DynamoDB tables to graph, e.g. [\"dev-course-catalog\", \"dev-user-progress\"]."
  type        = list(string)
  default     = []
}

variable "aurora_instance_ids" {
  description = "Aurora DB instance identifiers (not the cluster), e.g. [\"dev-curio-0\"]. The chosen metrics are instance-level."
  type        = list(string)
  default     = []
}

variable "route53_hosted_zone_id" {
  description = "Public hosted zone ID for the DNSQueries graph. null = no Route 53 section."
  type        = string
  default     = null
}

variable "route53_account_id" {
  description = <<-EOT
    Account that owns the hosted zone, if it isn't the dashboard's account.
    Needs CloudWatch cross-account cross-Region sharing set up first (the zone's
    account shares, the dashboard's account is the monitoring account), or the
    graph shows no data. null = the dashboard's own account.
  EOT
  type        = string
  default     = null
}
variable "email" {
  description = "email"
  type        = string
}

variable "api_log_group_name" {
  description = "CloudWatch Logs group the API writes to, for the identity-failure metric filter."
  type        = string
}

variable "catalog_table_name" {
  description = "DynamoDB catalog table the API reads"
  type        = string
}
