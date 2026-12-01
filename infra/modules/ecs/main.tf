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
  policy     = jsondecode({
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
