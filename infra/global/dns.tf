provider "aws" {
  alias  = "r53logs"
  region = "us-east-1"
}

resource "aws_route53_zone" "this" {
  name = var.domain_name

  tags = {
    ManagedBy   = "Terraform"
    Application = "curio"
  }
}

resource "aws_cloudwatch_log_group" "dns_query" {
  provider          = aws.r53logs
  name              = "/aws/route53/${var.domain_name}"
  retention_in_days = 30

  tags = {
    Application = "curio"
    ManagedBy   = "terraform"
  }
}

data "aws_iam_policy_document" "route53_logs" {
  provider = aws.r53logs

  statement {
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.dns_query.arn}:*"]

    principals {
      type        = "Service"
      identifiers = ["route53.amazonaws.com"]
    }
  }
}

resource "aws_cloudwatch_log_resource_policy" "route53" {
  provider        = aws.r53logs
  policy_name     = "curio-route53-query-logging"
  policy_document = data.aws_iam_policy_document.route53_logs.json
}

resource "aws_route53_query_log" "this" {
  zone_id                  = aws_route53_zone.this.zone_id
  cloudwatch_log_group_arn = aws_cloudwatch_log_group.dns_query.arn

  depends_on = [aws_cloudwatch_log_resource_policy.route53]
}

