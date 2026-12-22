variable "kubernetes_host" {
  description = "Kubernetes API server address Vault uses to review ServiceAccount tokens."
  type        = string
  default     = "https://kubernetes.default.svc:443"
}

variable "kubernetes_auth_path" {
  description = "Mount path of the Kubernetes auth method."
  type        = string
  default     = "kubernetes"
}

variable "admin_username" {
  description = "Name of the userpass admin user."
  type        = string
  default     = "admin"
}

variable "admin_password" {
  description = "Initial password of the userpass admin user. Random (unknown to anyone) when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

# Seed values for baseline secrets, used only when a secret is first created.
# Ephemeral: never stored in state or plan files.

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
  description = "Access key ID of the cert-manager-dns IAM user (terraform/dns). Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "cert_manager_route53_secret_access_key" {
  description = "Secret access key of the cert-manager-dns IAM user (terraform/dns). Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "ddns_route53_access_key_id" {
  description = "Access key ID of the ddns-updater IAM user (terraform/dns). Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "ddns_route53_secret_access_key" {
  description = "Secret access key of the ddns-updater IAM user (terraform/dns). Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}

variable "tailscale_auth_key" {
  description = "Tailscale OAuth client secret or auth key (tailscale/subnet-router). Placeholder when null."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true
}
