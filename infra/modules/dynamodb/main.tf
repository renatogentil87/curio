terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

resource "aws_dynamodb_table" "course_catalog" {
  name             = "${var.environment}-course-catalog"
  billing_mode     = "PAY_PER_REQUEST"
  hash_key         = "course_id"
  range_key        = "category"
  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"

  attribute {
    name = "course_id"
    type = "S"
  }
  attribute {
    name = "category"
    type = "S"
  }
  global_secondary_index {
    hash_key        = "category"
    name            = "category"
    range_key       = "course_id"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }
  tags = {
    "Name"        = "${var.environment}-ddb-course-catalog"
    "ManagedBy"   = "Terraform"
    "Environemnt" = "${var.environment}"
  }
}

resource "aws_dynamodb_table" "cart" {
  name         = "${var.environment}-cart"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "user_id"
  range_key    = "course_id"

  attribute {
    name = "user_id"
    type = "S"

  }
  attribute {
    name = "course_id"
    type = "S"
  }
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }
  point_in_time_recovery {
    enabled = true
  }
  tags = {
    "Name"        = "${var.environment}-ddb-course-catalog"
    "ManagedBy"   = "Terraform"
    "Environemnt" = "${var.environment}"
  }
}

resource "aws_dynamodb_table" "user_progress" {
  name         = "${var.environment}-user-progress"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "user_id"
  range_key    = "course_lesson_id"

  attribute {
    name = "user_id"
    type = "S"

  }
  attribute {
    name = "course_lesson_id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }
  tags = {
    "Name"        = "${var.environment}-ddb-course-catalog"
    "ManagedBy"   = "Terraform"
    "Environemnt" = "${var.environment}-curio"
    "Application" = "curio"
  }
}