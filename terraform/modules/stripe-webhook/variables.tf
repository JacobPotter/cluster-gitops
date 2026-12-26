variable "url" {
  description = "Public HTTPS URL that receives the events."
  type        = string
}

variable "enabled_events" {
  description = "Stripe event types to send."
  type        = list(string)
}

variable "description" {
  description = "Shown in the Stripe dashboard."
  type        = string
  default     = "Managed by Terraform (cluster-gitops)"
}
