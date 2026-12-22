# Seed values for baseline secrets (TF_VAR_*), passed to the module. Each is
# used only when its secret is first created, and never stored in state.

variable "vault_admin_password" {
  description = "Initial password of the Vault userpass admin user. Random (unknown to anyone) when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "poke_db_password" {
  description = "Initial poke-db Postgres password (poke-db/api and poke-db/postgres). Random when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "minio_root_user" {
  description = "Initial MinIO root user. \"minio-admin\" when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "minio_root_password" {
  description = "Initial MinIO root password. Random when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "grafana_admin_user" {
  description = "Initial Grafana admin user. \"admin\" when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "grafana_admin_password" {
  description = "Initial Grafana admin password. Random when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "github_app_id" {
  description = "GitHub App ID for Argo CD notifications. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "github_app_installation_id" {
  description = "GitHub App installation ID for Argo CD notifications. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "github_app_private_key" {
  description = "GitHub App private key (PEM) for Argo CD notifications. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "ghcr_username" {
  description = "GitHub username for pulling the private portfolio image from GHCR. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "ghcr_token" {
  description = "GitHub PAT (read:packages only) for pulling the private portfolio image from GHCR. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "cert_manager_route53_access_key_id" {
  description = "Access key ID of the cert-manager-dns IAM user (terraform/dns), seeded into cert-manager/route53. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "cert_manager_route53_secret_access_key" {
  description = "Secret access key of the cert-manager-dns IAM user (terraform/dns), seeded into cert-manager/route53. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "ddns_route53_access_key_id" {
  description = "Access key ID of the ddns-updater IAM user (terraform/dns), seeded into dns/ddns. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "ddns_route53_secret_access_key" {
  description = "Secret access key of the ddns-updater IAM user (terraform/dns), seeded into dns/ddns. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "tailscale_auth_key" {
  description = "Tailscale OAuth client secret or auth key, seeded into tailscale/subnet-router. Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}
