output "alb_arn" {
  value = aws_lb.this.arn
}

output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

# Needed for the Route 53 alias record.
output "alb_zone_id" {
  value = aws_lb.this.zone_id
}

output "alb_security_group_id" {
  value = aws_security_group.alb.id
}

output "target_group_arn" {
  value = aws_lb_target_group.web.arn
}

output "https_listener_arn" {
  value = aws_lb_listener.https.arn
}


# CloudWatch ALB metrics identify the load balancer and target group by their
# ARN suffix (app/<name>/<id> and targetgroup/<name>/<id>), not the full ARN.
output "alb_arn_suffix" {
  value = aws_lb.this.arn_suffix
}

output "target_group_arn_suffix" {
  value = aws_lb_target_group.web.arn_suffix
}
