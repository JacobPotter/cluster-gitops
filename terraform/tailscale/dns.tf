# MagicDNS for tailnet names (for example webwizards-router.<tailnet>).
resource "tailscale_dns_preferences" "this" {
  magic_dns = true
}

# Split DNS (docs/vpn.md, step 6): only these domains go to the home resolver.
resource "tailscale_dns_split_nameservers" "home" {
  for_each = var.split_dns_domains

  domain      = each.value
  nameservers = [var.home_dns_server]
}
