variable "zone_name" {
  description = "Apex domain of the public hosted zone, without a trailing dot (e.g. webwizardssoftware.com)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$", var.zone_name))
    error_message = "zone_name must be a lowercase domain name without a trailing dot."
  }
}

variable "comment" {
  description = "Hosted zone comment."
  type        = string
  default     = "Managed by Terraform (terraform/dns)"
}

variable "apex_ip" {
  description = "Initial IPv4 address of the apex A record. Only used at creation: the DDNS CronJob owns the value afterwards."
  type        = string

  validation {
    condition     = can(cidrhost("${var.apex_ip}/32", 0))
    error_message = "apex_ip must be an IPv4 address."
  }
}

variable "apex_ttl" {
  description = "TTL of the apex A record."
  type        = number
  default     = 300
}

variable "records" {
  description = <<-EOT
    Record sets keyed by a stable identifier. name is relative to the zone ("" for the apex,
    "*.poke-db" for a wildcard); records holds the values exactly as Route53 expects them
    (TXT values without surrounding quotes, MX as "<priority> <host>"). Do not include the
    apex A, NS or SOA: the module and Route53 own those.
  EOT
  type = map(object({
    name    = string
    type    = string
    ttl     = optional(number, 300)
    records = list(string)
  }))
  default = {}

  validation {
    condition = alltrue([
      for r in values(var.records) :
      !(r.name == "" && contains(["A", "NS", "SOA"], upper(r.type)))
    ])
    error_message = "Apex A, NS and SOA records are managed by the module and Route53; remove them from records."
  }

  validation {
    condition = alltrue([
      for r in values(var.records) :
      !(r.name == "" && upper(r.type) == "CNAME")
    ])
    error_message = "A CNAME cannot exist at the zone apex."
  }

  validation {
    condition     = length(distinct([for r in values(var.records) : "${lower(r.name)}/${upper(r.type)}"])) == length(var.records)
    error_message = "Each name/type pair may appear only once; merge values (e.g. several TXT strings) into one entry."
  }
}
