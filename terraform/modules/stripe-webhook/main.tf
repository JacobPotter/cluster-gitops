# A Stripe webhook endpoint. The provider reads STRIPE_API_KEY from the
# environment. Run with OpenTofu by Crossplane, from Workspace resources
# (apps/herbal-natural/templates/stripe-webhook.yaml), so it must stay valid in
# both Terraform and OpenTofu.
resource "stripe_webhook_endpoint" "this" {
  url            = var.url
  enabled_events = var.enabled_events
  description    = var.description
}
