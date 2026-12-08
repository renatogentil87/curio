# Outputs of the web tier service module.

output "service_name" {
  description = "ECS service name. Use with aws ecs describe-services / execute-command."
  value       = aws_ecs_service.web.name
}

output "task_definition_arn" {
  description = "Task definition revision the service is running."
  value       = aws_ecs_task_definition.web.arn
}

output "task_security_group_id" {
  description = "Web task security group. Reference it to allow traffic from the web tier."
  value       = aws_security_group.web_task.id
}

output "log_group_name" {
  description = "CloudWatch log group for the web containers."
  value       = aws_cloudwatch_log_group.ecs_web_curios.name
}

output "task_role_arn" {
  description = "Role the web application code runs as."
  value       = aws_iam_role.curio_task_role.arn
}

output "execution_role_arn" {
  description = "Role Fargate uses to pull the image and write logs."
  value       = aws_iam_role.fargate_execution_role.arn
}
