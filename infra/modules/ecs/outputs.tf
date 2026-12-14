output "api_respository_url" {
  value = aws_ecr_repository.api-curio.repository_url
}

output "api_log_group_name" {
  value = aws_cloudwatch_log_group.ecs_api_curios.name
}

output "execution_role_arn" {
  value = aws_iam_role.fargate_execution_role.arn
}

output "task_role_arn" {
  value = aws_iam_role.curio_task_role.arn
}

output "ecs_cluster_arn" {
  value = aws_ecs_cluster.this.arn

}
output "api_target_group_arn" {
  value = aws_lb_target_group.api.arn
}
output "api_alb_dns_name" {
  value = aws_lb.api.dns_name # the internal DNS name you'll curl from inside the VPC
}

output "ecs_cluster_id" {
  value = aws_ecs_cluster.this.id
}


# For the CloudWatch dashboard (modules/observability). ALB metrics use the
# ARN suffix as their dimension; ECS metrics use the cluster and service names.
output "api_alb_arn_suffix" {
  value = aws_lb.api.arn_suffix
}

output "api_target_group_arn_suffix" {
  value = aws_lb_target_group.api.arn_suffix
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.this.name
}

output "api_service_name" {
  value = aws_ecs_service.api.name
}
