# Records carried over from the IONOS zone of var.primary_domain. These are public
# DNS data, not secrets, so they live in Git and every change is a reviewed PR.
#
# Carried over from the full IONOS DNS export of 2026-12-10 (MX, SPF, _dmarc,
# autodiscover and the three DKIM CNAMEs). Not carried over on purpose:
# - argo, poke-db, *.poke-db: declared in main.tf (they now point at the apex,
#   not at devopswiz.duckdns.org, so the DDNS job keeps them current);
# - _domainconnect: IONOS Domain Connect helper, useless once DNS leaves IONOS.
# zone_export_complete stays false until scripts/verify-dns-zone.sh -c passes
# against the Route53 nameservers (docs/route53-cutover.md, sections 1-3); the
# cutover_gate check warns on every plan until then.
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
    dkim_s42582890 = {
      name    = "s42582890._domainkey"
      type    = "CNAME"
      records = ["s42582890.dkim.ionos.com."]
    }
    dkim_s1_ionos = {
      name    = "s1-ionos._domainkey"
      type    = "CNAME"
      records = ["s1.dkim.ionos.com."]
    }
    dkim_s2_ionos = {
      name    = "s2-ionos._domainkey"
      type    = "CNAME"
      records = ["s2.dkim.ionos.com."]
    }
  }
}
