output "db_endpoint" {
  description = "Aurora writer endpoint (use as the SSM tunnel host)"
  value       = module.database.cluster_endpoint
}

output "db_secret_arn" {
  description = "Secrets Manager ARN for the Aurora master password"
  value       = module.database.master_user_secret_arn
  sensitive   = true
}

output "db_name" {
  value = "curio"
}

