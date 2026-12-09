output "zone_id" {
  description = "Route53 hosted zone ID."
  value       = aws_route53_zone.this.zone_id
}

output "zone_arn" {
  description = "ARN of the hosted zone (for IAM policies)."
  value       = aws_route53_zone.this.arn
}

output "name_servers" {
  description = "Route53 nameservers assigned to the zone (set these at the registrar)."
  value       = aws_route53_zone.this.name_servers
}

output "apex" {
  description = "Apex FQDN of the zone, without a trailing dot."
  value       = var.zone_name
}
