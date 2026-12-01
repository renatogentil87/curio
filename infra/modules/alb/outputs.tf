output "api_target_group_arn" {
  value = aws_lb_target_group.api.arn
}
output "api_alb_dns_name" {
  value = aws_lb.api.dns_name   # the internal DNS name you'll curl from inside the VPC
}