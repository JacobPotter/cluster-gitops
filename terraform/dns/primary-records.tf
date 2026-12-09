# Records carried over from the IONOS zone of var.primary_domain. These are public
# DNS data, not secrets, so they live in Git and every change is a reviewed PR.
#
# This is a PARTIAL list: it holds only what a public `dig` showed on 2026-12-09
# (MX, SPF, _dmarc, autodiscover). DKIM selectors, verification TXT records, SRV
# and CAA records are invisible to dig and are NOT here yet. Do not invent them.
# Before zone_export_complete can be set to true, add every record from the full
# IONOS export (docs/route53-cutover.md, section 1). Until then the cutover_gate
# check warns on every plan and the nameservers must not be switched.
#
# Notes:
# - Leave out the apex A, NS and SOA, and the CNAMEs declared in main.tf.
# - Each element of records is a separate TXT record in the set (fine for SPF plus a
#   verification TXT at one name, wrong for one DKIM key).
# - A TXT character string holds at most 255 characters. Keep a long value (DKIM key) as
#   exactly ONE list element and split it inside that HCL string with \"\":
#     records = ["v=DKIM1; k=rsa; p=<first-chunk>\"\"<rest>"]
#   Each segment must be <= 255 characters; the interior \"\" yields two quoted character
#   strings in one TXT record. Do not wrap the value in extra quotes: the provider adds them.
# - Merge values that share a name and type into one entry.

locals {
  primary_carried_records = {
    mx = {
      name    = ""
      type    = "MX"
      records = ["10 mx00.ionos.com.", "10 mx01.ionos.com."]
    }
    spf = {
      name    = ""
      type    = "TXT"
      records = ["v=spf1 include:_spf-us.ionos.com ~all"]
    }
    dmarc = {
      name    = "_dmarc"
      type    = "CNAME"
      records = ["dmarc.ionos.com."]
    }
    autodiscover = {
      name    = "autodiscover"
      type    = "CNAME"
      records = ["adsredir.ionos.info."]
    }
  }
}
