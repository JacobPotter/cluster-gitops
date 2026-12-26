output "signing_secret" {
  description = "Signing secret. Stripe returns it only on creation, so it is kept in state."
  value       = stripe_webhook_endpoint.this.secret
  sensitive   = true
}
