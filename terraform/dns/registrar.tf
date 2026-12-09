# aws_route53domains_registered_domain never registers or transfers a domain:
# it only takes over the settings of a domain already in Route53 Domains
# (register-domain / transfer-domain are one-off paid CLI actions), and
# destroying it only drops it from state. Gated so that nothing is managed
# before the transfer / registration has completed.

resource "aws_route53domains_registered_domain" "primary" {
  provider = aws.us_east_1
  count    = var.manage_registration ? 1 : 0

  domain_name = var.primary_domain
  auto_renew  = true

  dynamic "name_server" {
    for_each = module.primary.name_servers
    content {
      name = name_server.value
    }
  }

  tags = {
    ManagedBy = "Terraform"
  }

  lifecycle {
    precondition {
      condition     = var.zone_export_complete
      error_message = "manage_registration requires zone_export_complete = true (the DNS cutover must be finished before the registration is managed)."
    }
  }
}

resource "aws_route53domains_registered_domain" "personal" {
  provider = aws.us_east_1
  count    = var.manage_personal_registration ? 1 : 0

  domain_name = var.personal_domain
  auto_renew  = true

  dynamic "name_server" {
    for_each = local.manage_personal_zone ? module.personal[0].name_servers : []
    content {
      name = name_server.value
    }
  }

  tags = {
    ManagedBy = "Terraform"
  }

  lifecycle {
    precondition {
      condition     = local.manage_personal_zone
      error_message = "manage_personal_registration requires personal_domain_zone_id (adopt the zone register-domain created first)."
    }
  }
}
