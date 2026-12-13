terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_ecr_repository" "api-curio" {
  name                 = "${var.environment}-curio-api"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false

  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "api" {
  repository = aws_ecr_repository.api-curio.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}

# Cross-account push for the app pipeline's build role. Same design as in
# modules/ecr (account principal narrowed by aws:PrincipalArn); see the comment there.
data "aws_iam_policy_document" "api_push" {
  count = var.push_role_arn == null ? 0 : 1

  statement {
    sid = "AppPipelinePush"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${split(":", var.push_role_arn)[4]}:root"]
    }
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:DescribeImages",
    ]
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [var.push_role_arn]
    }
  }
}

resource "aws_ecr_repository_policy" "api_push" {
  count      = var.push_role_arn == null ? 0 : 1
  repository = aws_ecr_repository.api-curio.name
  policy     = data.aws_iam_policy_document.api_push[0].json
}

## ECS CW Log Group

resource "aws_cloudwatch_log_group" "ecs_api_curios" {
  name              = "/ecs/${var.environment}-curio-api"
  retention_in_days = 30

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_iam_role" "fargate_execution_role" {
  name = "${var.environment}-curio-api-execution"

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
  name = "${var.environment}-curio-api-task"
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
  name = "${var.environment}-curio-api-ecs-exec"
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

resource "aws_iam_role_policy" "task_catalog_read" {
  name = "${var.environment}-curio-api-catalog-read"
  role = aws_iam_role.curio_task_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "dynamodb:GetItem",
        "dynamodb:Query",
        "dynamodb:BatchGetItem"
      ]
      Resource = [
        var.catalog_table_arn,
        "${var.catalog_table_arn}/index/*"
      ]
    }]
  })
}

resource "aws_ecs_cluster" "this" {
  name = "${var.environment}-curio"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_ecs_task_definition" "api" {
  family                   = "${var.environment}-curio-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.fargate_execution_role.arn
  task_role_arn            = aws_iam_role.curio_task_role.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"

  }

  container_definitions = jsonencode([
    {
      name      = "api"
      image     = var.api_image_url
      essential = true
      environment = [
        { name = "CATALOG_TABLE", value = var.catalog_table_name },
        { name = "CONTENT_BUCKET", value = var.content_bucket_name },
        { name = "EXPECTED_ALB_ARN", value = var.alb_web_arn },
        { name = "CLIENT_ID", value = var.cognito_client_id },
      { name = "AWS_REGION", value = var.aws_region }]
      portMappings = [
        {
          containerPort = 8000
          protocol      = "tcp"

      }]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs_api_curios.name
          "awslogs-region"        = var.region
          "awslogs-stream-prefix" = "api"
        }
      }
  }])
  tags = {
    Application = "curio"
    Enviroment  = var.environment
    ManagedBy   = "Terraform"
  }
}

resource "aws_ecs_service" "api" {
  name                   = "${var.environment}-curio-api"
  cluster                = aws_ecs_cluster.this.id
  task_definition        = aws_ecs_task_definition.api.arn
  desired_count          = 1
  launch_type            = "FARGATE"
  enable_execute_command = true
  network_configuration {
    subnets          = var.private_subnets_ids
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

  # The app pipeline deploys new images by registering a new task definition
  # revision and pointing the service at it. Without this, every infra apply
  # would move the service back to the revision Terraform knows about.
  #
  # Trade-off (CodePipeline ECS action docs): the pipeline copies the revision
  # the SERVICE IS RUNNING and only swaps the image. A Terraform change to the
  # task definition (for example a new environment variable) registers a new
  # revision that nothing runs, and later app deploys ignore it. To roll out
  # such a change, point the service at the new revision once, by hand:
  #   aws ecs update-service --cluster <c> --service <s> --task-definition <family>
  # then the next app deploy builds on it.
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

### ALB Configuration

resource "aws_lb" "api" {
  name               = "${var.environment}-curio-api"
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.api_alb.id]
  subnets            = var.private_subnets_ids

  tags = {
    Application = "curio"
    Environment = var.environment
    ManageBy    = "Terraform"
  }
}

resource "aws_lb_target_group" "api" {
  name        = "${var.environment}-curio-api"
  port        = 8000
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    path                = "/health"
    port                = "traffic-port"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 15
    matcher             = "200"
  }

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_lb_listener" "api" {
  load_balancer_arn = aws_lb.api.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}

resource "aws_security_group" "api_alb" {
  name_prefix = "${var.environment}-curio-api-alb-"
  description = "Internal ALB for the API tier"
  vpc_id      = var.vpc_id

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_security_group" "api_task" {
  name_prefix = "${var.environment}-curio-api-task-"
  description = "Fargate tasks for the API tier"
  vpc_id      = var.vpc_id

  tags = {
    Application = "curio"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_vpc" {
  security_group_id = aws_security_group.api_alb.id
  description       = "HTTP from inside the VPC"
  cidr_ipv4         = var.vpc_cidr
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_tasks" {
  security_group_id            = aws_security_group.api_alb.id
  description                  = "To API tasks on 8000"
  referenced_security_group_id = aws_security_group.api_task.id
  from_port                    = 8000
  to_port                      = 8000
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "task_from_alb" {
  security_group_id            = aws_security_group.api_task.id
  description                  = "From the internal ALB on 8000"
  referenced_security_group_id = aws_security_group.api_alb.id
  from_port                    = 8000
  to_port                      = 8000
  ip_protocol                  = "tcp"
}

# endpoints on 443 for logs, and later DynamoDB/Secrets). Allow all egress.
resource "aws_vpc_security_group_egress_rule" "task_all_out" {
  security_group_id = aws_security_group.api_task.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_iam_role_policy" "s3_content_role" {
  name = "${var.environment}-curio-s3-content-role"
  role = aws_iam_role.curio_task_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:GetObject",
      ]
      Resource = "${var.content_bucket_arn}/courses/*"
    }]
  })
}