output "api_respository_url" {
  value = aws_ecr_repository.api-curio.repository_url
}

output "api_log_group_name" {
  value = aws_cloudwatch_log_group.ecs_api_curios.name
}

output "execution_role_arn"{
  value = aws_iam_role.fargate_execution_role.arn
}

output "task_role_arn" {
  value = aws_iam_role.curio_task_role.arn
}

output "ecs_cluster_arn" {
  value = aws_ecs_cluster.this.arn

}