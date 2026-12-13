terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_ecr_repository" "this" {
  name                 = "${var.environment}-curio-${var.service}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false

  image_scanning_configuration {
    scan_on_push = true
  }
  encryption_configuration {
    encryption_type = "AES256"
  }
  tags = {
    Application = "curio"
    Environment = var.environment
    Service     = var.service
    ManagedBy   = "Terraform"
  }
}

resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last ${var.keep_images} images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = var.keep_images
      }
      action = { type = "expire" }
    }]
  })
}

# ----------------------------------------------------------------------------
# Cross-account push: lets the app pipeline's build role (central account) push
# images to this repository. Only created when push_role_arn is set.
#
# The principal is the role's ACCOUNT, narrowed to the one role by the
# aws:PrincipalArn condition. Naming the role itself as principal would fail
# if the role didn't exist yet; this form works either way and grants the same.
# The role also needs the matching ECR permissions in its own policy.
# ----------------------------------------------------------------------------
data "aws_iam_policy_document" "push" {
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

resource "aws_ecr_repository_policy" "push" {
  count      = var.push_role_arn == null ? 0 : 1
  repository = aws_ecr_repository.this.name
  policy     = data.aws_iam_policy_document.push[0].json
}
