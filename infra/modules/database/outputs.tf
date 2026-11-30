output "cluster_endpoint" {
  description = "Writer endpoint (use this for the Alembic tunnel host)"
  value       = aws_rds_cluster.this.endpoint
}

output "reader_endpoint" {
  value = aws_rds_cluster.this.reader_endpoint
}

output "database_name" {
  value = aws_rds_cluster.this.database_name
}

output "port" {
  value = aws_rds_cluster.this.port
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret ARN (from manage_master_user_password)"
  value       = aws_rds_cluster.this.master_user_secret[0].secret_arn
  sensitive   = true
}

output "security_group_id" {
  description = "Attach this as an allowed source elsewhere if needed"
  value       = aws_security_group.aurora.id
}
