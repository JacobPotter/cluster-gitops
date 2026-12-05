variable "aws_region" {
  description = "AWS region for the Vault auto-unseal key."
  type        = string
  default     = "us-east-2"
}

variable "kms_key_alias" {
  description = "Alias assigned to the Vault auto-unseal KMS key."
  type        = string
  default     = "alias/vault-auto-unseal"
}

variable "vault_iam_user_name" {
  description = "Existing IAM user whose KMS policy is managed by this stack."
  type        = string
  default     = "vault-kms-unseal"
}
