variable "minio_server" {
  description = "MinIO S3 API host:port; scripts/apply-terraform.sh port-forwards svc/minio here."
  type        = string
  default     = "127.0.0.1:19000"
}

variable "credential_version" {
  description = "Bump to rotate every MinIO service user's secret (MinIO and Vault together)."
  type        = number
  default     = 1
}
