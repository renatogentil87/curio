
output "zone_id" {
  value = aws_route53_zone.parent.zone_id
}

output "zone_name_servers" {
  value = aws_route53_zone.parent.name_servers
}