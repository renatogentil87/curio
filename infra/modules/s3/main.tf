terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_s3_bucket" "curio-videos" {
  bucket = "${var.environment}-curio-videos"
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Terraform  = "True"
    Env        = var.environment
    Governance = "True"
  }
}


