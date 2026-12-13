terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}


## ECS CW Log Group
resource "aws_cloudwatch_log_group" "ecs_web_curios" {
  name              = "/ecs/${var.environment}-curio-web"
  retention_in_days = 7

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role" "fargate_execution_role" {
  name = "${var.environment}-curio-web-execution"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role_policy_attachment" "fargate_task_role_policy" {
  role       = aws_iam_role.fargate_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "curio_task_role" {
  name = "${var.environment}-curio-web-task"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role_policy" "task_exec_command" {
  name = "${var.environment}-curio-web-ecs-exec"
  role = aws_iam_role.curio_task_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ssmmessages:CreateControlChannel",
        "ssmmessages:CreateDataChannel",
        "ssmmessages:OpenControlChannel",
        "ssmmessages:OpenDataChannel"
      ]
      Resource = "*"
    }]
  })
}

resource "aws_ecs_task_definition" "web" {
  family                   = "${var.environment}-curio-web"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.fargate_execution_role.arn
  task_role_arn            = aws_iam_role.curio_task_role.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"

  }

  container_definitions = jsonencode([
    {
      name      = "web"
      image     = "${var.image_url}"
      essential = true
      environment = [
        { name = "API_BASE_URL", value = var.api_base_url },
        { name = "COGNITO_DOMAIN", value = var.cognito_domain },
        { name = "CLIENT_ID", value = var.client_id },
        { name = "LOGOUT_URL", value = var.logout_url },
        { name = "EXPECTED_ALB_ARN", value = var.alb_arn },
        { name = "AWS_REGION", value = var.region },
      ]
      portMappings = [
        {
          containerPort = var.container_port
          protocol      = "tcp"

      }]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs_web_curios.name
          "awslogs-region"        = var.region
          "awslogs-stream-prefix" = "web"
        }
      }
  }])
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}



resource "aws_ecs_service" "web" {
  name                   = "${var.environment}-curio-web"
  cluster                = var.ecs_cluster_arn
  task_definition        = aws_ecs_task_definition.web.arn
  desired_count          = var.desired_count
  launch_type            = "FARGATE"
  enable_execute_command = true
  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.web_task.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "web"
    container_port   = var.container_port
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # The app pipeline owns which task definition revision runs (see the same
  # block in modules/ecs for the trade-off).
  lifecycle {
    ignore_changes = [task_definition]
  }
  health_check_grace_period_seconds = 60
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_security_group" "web_task" {
  name_prefix = "${var.environment}-curio-web-task-"
  description = "Fargate tasks for the web tier"
  vpc_id      = var.vpc_id

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}
resource "aws_vpc_security_group_ingress_rule" "ingress_from_webalb" {
  ip_protocol                  = "tcp"
  referenced_security_group_id = var.alb_security_group_id
  from_port                    = var.container_port
  to_port                      = var.container_port
  security_group_id            = aws_security_group.web_task.id
}

# endpoints on 443 for logs, and later DynamoDB/Secrets). Allow all egress.
resource "aws_vpc_security_group_egress_rule" "task_all_out" {
  security_group_id = aws_security_group.web_task.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_egress_rule" "egress_to_internal_api_elb" {
  security_group_id = aws_security_group.web_task.id
  description       = "All outbound"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
}