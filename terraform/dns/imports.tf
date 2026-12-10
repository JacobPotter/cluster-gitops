# register-domain creates a hosted zone on its own. Adopt that zone instead of
# creating a second one (the delegation would point at the wrong zone).
# Empty until personal_domain_zone_id is set, so it is a no-op before registration.
import {
  for_each = local.manage_personal_zone ? toset([var.personal_domain_zone_id]) : toset([])

  to = module.personal[0].aws_route53_zone.this
  id = each.value
}

# The registrar created this domain separately; import its settings before
# enabling Terraform management so the plan cannot attempt to register it again.
import {
  for_each = var.manage_personal_registration ? toset([var.personal_domain]) : toset([])

  to = aws_route53domains_registered_domain.personal[0]
  id = each.value
}

# Created by hand in the Route 53 console during the Google Workspace move.
import {
  to = module.primary.aws_route53_record.this["dkim_google"]
  id = "Z073642030CS7GIUTBWTC_google._domainkey.webwizardssoftware.com_TXT"
}
