
output "zone_id" {
  value = aws_route53_zone.this.zone_id
}

output "zone_name_servers" {
  value = aws_route53_zone.this.name_servers
}