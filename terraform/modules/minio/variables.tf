variable "assets_bucket" {
  description = "Bucket for poke-db sprites, artwork and generated assets."
  type        = string
  default     = "poke-assets"
}

variable "backups_bucket" {
  description = "Bucket for database and cluster snapshots."
  type        = string
  default     = "cluster-backups"
}

variable "preview_asset_retention_days" {
  description = "Days before objects under previews/ in the assets bucket expire."
  type        = number
  default     = 7
}

variable "backup_retention_days" {
  description = "Days before objects in the backups bucket expire."
  type        = number
  default     = 30
}

variable "noncurrent_version_retention_days" {
  description = "Days before noncurrent backup versions expire."
  type        = number
  default     = 7
}

variable "credential_version" {
  description = "Bump to rotate every service user's secret (MinIO and Vault together)."
  type        = number
  default     = 1
}

variable "s3_endpoint" {
  description = "In-cluster S3 endpoint written to Vault for workloads."
  type        = string
  default     = "http://minio.minio.svc.cluster.local:9000"
}

variable "s3_region" {
  description = "Region name written to Vault for S3 clients that require one."
  type        = string
  default     = "us-east-1"
}

variable "vault_kv_mount" {
  description = "KV-v2 mount the credentials are written to."
  type        = string
  default     = "secret"
}

variable "media_bucket" {
  description = "Bucket for Herbal Natural product images, readable without credentials."
  type        = string
  default     = "herbal-media"
}

variable "media_previews_bucket" {
  description = "Bucket for images uploaded in Herbal Natural previews, readable without credentials."
  type        = string
  default     = "herbal-media-previews"
}
