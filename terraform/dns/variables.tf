variable "aws_region" {
  description = "Default AWS region. Route53 and IAM are global; the registrar uses the us_east_1 alias."
  type        = string
  default     = "us-east-2"
}

variable "aws_account_id" {
  description = "AWS account that owns the DNS zones and IAM users."
  type        = string
  default     = "124393376418"
}

variable "home_ip" {
  description = "Initial apex A value for every zone (current home IP: curl -s https://checkip.amazonaws.com). Ignored after creation: the DDNS CronJob owns it."
  type        = string
}

variable "primary_domain" {
  description = "Main domain, moving from IONOS DNS (and later the IONOS registrar) to Route53."
  type        = string
  default     = "webwizardssoftware.com"
}

variable "zone_export_complete" {
  description = "Cutover gate. Set to true only in a reviewed commit, after the full IONOS zone export is in primary-records.tf and scripts/verify-dns-zone.sh -c passes against the Route53 nameservers (docs/route53-cutover.md, section 2)."
  type        = bool
  default     = false
}

variable "personal_domain" {
  description = "Personal domain registered in Route53 Domains for the portfolio."
  type        = string
  default     = "jacoblpotter.me"
}

variable "personal_domain_zone_id" {
  description = "ID of the hosted zone that register-domain created for personal_domain. While null the personal zone is not managed at all (avoids creating a duplicate zone); once set, imports.tf adopts it."
  type        = string
  default     = "Z07360395A0XL0B1VIZD"

  validation {
    condition     = var.personal_domain_zone_id == null || can(regex("^Z[A-Z0-9]+$", var.personal_domain_zone_id))
    error_message = "personal_domain_zone_id must be a bare hosted zone ID such as Z0123456789ABCDEFGHIJ (no /hostedzone/ prefix)."
  }
}

variable "personal_domain_zone_comment" {
  description = "Comment of the adopted personal zone. The default matches the zone register-domain creates, so the import plans without a comment change."
  type        = string
  default     = "HostedZone created by Route53 Registrar"
}

variable "manage_registration" {
  description = "Manage the primary_domain registration (nameservers, auto-renew). Set to true only after the IONOS -> Route53 Domains transfer has completed."
  type        = bool
  default     = false
}

variable "manage_personal_registration" {
  description = "Manage the personal_domain registration (nameservers, auto-renew). Set to true only after register-domain has succeeded and personal_domain_zone_id is set."
  type        = bool
  default     = true
}
