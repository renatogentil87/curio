variable "tags" {
  description = "Tags to set on the bucket."
  type        = map(string)
  default     = {}
}

variable "region" {
  description = "AWS region for all resources in this stack."
  type        = string
  default     = "ca-central-1"
}

# Name of the deploy role in each spoke (created by infra/bootstrap). The spoke
# account IDs come from SSM (see ssm.tf), so no ARNs live in this repo.
variable "deployer_role_name" {
  description = "Name of the per-spoke deployer role this stack assumes."
  type        = string
  default     = "shopflow-governance-deployer"
}

# SSM parameter (central account) holding the AWS Organizations ID. The ID scopes
# the central event bus policy so only accounts in the org can forward events.
# The parameter is created by hand. Must stay under /curio/accounts/ so the
# curio-governance-codebuild role can read it (infra/cicd SeedParams statement).
variable "organization_id_param_name" {
  description = "SSM parameter name that holds the Organizations ID (o-xxxxxxxxxx)."
  type        = string
  default     = "/curio/accounts/org-id"
}

variable "domain_name" {
  type    = string
  default = "curio.tools.rrdog.people.aws.dev"
}

variable "route53_zone_id" {
  type    = string
  default = "Z0209026UGN9PELUYCU3"
}