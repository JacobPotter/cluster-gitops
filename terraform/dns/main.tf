locals {
  # Every public hostname is a CNAME to its apex, so the DDNS job only has to
  # keep the apex A records current.
  primary_records = merge(local.primary_carried_records, {
    argo = {
      name    = "argo"
      type    = "CNAME"
      records = [var.primary_domain]
    }
    poke_db = {
      name    = "poke-db"
      type    = "CNAME"
      records = [var.primary_domain]
    }
    poke_db_previews = {
      name    = "*.poke-db"
      type    = "CNAME"
      records = [var.primary_domain]
    }
    # Stripe reaches the previews' webhooks here. "*" also matches these names,
    # except while an _acme-challenge record exists under herbal-preview.
    herbal_previews = {
      name    = "*.herbal-preview"
      type    = "CNAME"
      records = [var.primary_domain]
    }
    portfolio = {
      name    = "portfolio"
      type    = "CNAME"
      records = [var.primary_domain]
    }
    www = {
      name    = "www"
      type    = "CNAME"
      records = [var.primary_domain]
    }
    # wwsd-site PR previews (pr-<N>.<primary>).
    wildcard = {
      name    = "*"
      type    = "CNAME"
      records = [var.primary_domain]
    }
  })

  manage_personal_zone = var.personal_domain_zone_id != null

  # Zones the scoped IAM users may change, keyed by apex.
  managed_zones = merge(
    { (module.primary.apex) = module.primary.zone_arn },
    local.manage_personal_zone ? { (module.personal[0].apex) = module.personal[0].zone_arn } : {},
  )
}

module "primary" {
  source = "../modules/route53-zone"

  zone_name = var.primary_domain
  apex_ip   = var.home_ip
  records   = local.primary_records
}

module "personal" {
  source = "../modules/route53-zone"
  count  = local.manage_personal_zone ? 1 : 0

  zone_name = var.personal_domain
  comment   = var.personal_domain_zone_comment
  apex_ip   = var.home_ip
  records = {
    www = {
      name    = "www"
      type    = "CNAME"
      records = [var.personal_domain]
    }
    # Portfolio PR previews (pr-<N>.<personal>).
    wildcard = {
      name    = "*"
      type    = "CNAME"
      records = [var.personal_domain]
    }
  }
}

# Warns on every plan until the full IONOS export has been carried over.
check "cutover_gate" {
  assert {
    condition     = var.zone_export_complete
    error_message = "zone_export_complete = false: do NOT switch the ${var.primary_domain} nameservers at IONOS yet. Carry over the full IONOS zone export in primary-records.tf and pass scripts/verify-dns-zone.sh -c first (docs/route53-cutover.md, sections 1-3)."
  }
}
