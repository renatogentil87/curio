terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_lb" "api" {
  name = "${var.environment}-curio-api"
  internal = true
  load_balancer_type = "application"
  security_groups = [aws_security_group.api_alb.id]
  subnets = var.private_subnets_ids

  tags = {
    Application = "curio"
    Environment = var.environment
    ManageBy = "Terraform"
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