terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_ecr_repository" "api-curio" {
  name = "${var.environment}-curio-api"
  image_tag_mutability = "IMMUTABLE"
  force_delete = false

  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "api" {
  repository = aws_ecr_repository.api-curio.name
  policy     = jsonencode({
    rules = [{
      rulePriority = 1
      description = "Keep last 10 images"
      selection = {
        tagStatus = "any"
        countType = "imageCountMoreThan"
        countNumber = 10
      }
      action = {type = "expire"}
    }]
  })
}

## ECS CW Log Group

resource "aws_cloudwatch_log_group" "ecs_api_curios" {
  name = "/ecs/${var.environment}-curio-api"
  retention_in_days = 30

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy = "Terraform"
  }
}

resource "aws_iam_role" "fargate_execution_role" {
  name = "${var.environment}-curio-api-execution"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com"}
      Action = "sts:AssumeRole"
    }]
  })
  tags = {
      Application = "curio"
      Environment  = var.environment
      ManagedBy = "Terraform"
    }
}

resource "aws_iam_role_policy_attachment" "fargate_task_role_policy" {
  role       = aws_iam_role.fargate_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "curio_task_role" {
  name = "${var.environment}-curio-api-task"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com"}
      Action = "sts:AssumeRole"
    }]
  })
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy = "Terraform"
  }
}

# NOT YET — add when the app actually calls DynamoDB
# resource "aws_iam_role_policy" "task_dynamodb" {
#   role = aws_iam_role.task.id
#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [{
#       Effect   = "Allow"
#       Action   = ["dynamodb:GetItem", "dynamodb:Query", "dynamodb:BatchGetItem"]
#       Resource = [<catalog table ARN>, "<catalog table ARN>/index/*"]
#     }]
#   })
# }

resource "aws_ecs_cluster" "this" {
  name = "${var.environment}-curio"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy = "Terraform"
  }
}

resource "aws_ecs_task_definition" "api" {
  family = "${var.environment}-curio-api"
  requires_compatibilities = ["FARGATE"]
  network_mode = "awsvpc"
  cpu = 256
  memory = 512
  execution_role_arn = aws_iam_role.fargate_execution_role.arn
  task_role_arn = aws_iam_role.curio_task_role.arn

  container_definitions = jsonencode([
    {
      name = "api"
      image = "${var.api_image_url}"
      essential = true

      portMappings = [
        {
          containerPort = 8000
          protocol = "tcp"

        }]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group" = aws_cloudwatch_log_group.ecs_api_curios.name
          "awslogs_region" = var.region
          "awslogs-stream-prefix" = "api"
        }
      }
    }])
  tags = {
    Application = "curio"
    Enviroment = var.environment
    ManagedBy = "Terraform"
  }
}

resource "aws_ecs_service" "api" {
  name            = "${var.environment}-curio-api"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.api.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.api_task.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.api.arn
    container_name   = "api"
    container_port   = 8000
  }

  depends_on = [aws_lb_listener.api]
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  health_check_grace_period_seconds = 60
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}