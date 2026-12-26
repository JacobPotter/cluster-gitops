# A Stripe webhook endpoint. The provider reads STRIPE_API_KEY from the
# environment. Run in HCP Terraform by the operator, from Module resources
# (apps/herbal-natural/templates/stripe-webhook.yaml).
resource "stripe_webhook_endpoint" "this" {
  url            = var.url
  enabled_events = var.enabled_events
  description    = var.description
}
