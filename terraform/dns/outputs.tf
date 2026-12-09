output "primary_zone_id" {
  description = "Hosted zone ID of the primary domain."
  value       = module.primary.zone_id
}

output "primary_name_servers" {
  description = "Route53 nameservers of the primary domain: set these at IONOS, then pass them to transfer-domain."
  value       = module.primary.name_servers
}

output "personal_zone_id" {
  description = "Hosted zone ID of the personal domain (null until adopted)."
  value       = local.manage_personal_zone ? module.personal[0].zone_id : null
}

output "personal_name_servers" {
  description = "Route53 nameservers of the personal domain (null until adopted)."
  value       = local.manage_personal_zone ? module.personal[0].name_servers : null
}

output "ddns_records" {
  description = "Apex A records the DDNS CronJob keeps on the home IP (platform/dns ddns.records)."
  value       = [for apex in local.apexes : { name = apex, zone = apex }]
}

output "cert_manager_iam_user" {
  description = "IAM user for cert-manager DNS-01 (create its key with aws iam create-access-key)."
  value       = aws_iam_user.cert_manager_dns.name
}

output "ddns_iam_user" {
  description = "IAM user for the DDNS CronJob (create its key with aws iam create-access-key)."
  value       = aws_iam_user.ddns_updater.name
}

output "cutover_ready" {
  description = "false until the full IONOS zone export is carried over and verified; do not switch nameservers before."
  value       = var.zone_export_complete
}
