output "kms_key_arn" {
  description = "ARN of the Vault auto-unseal KMS key."
  value       = aws_kms_key.vault_auto_unseal.arn
}

output "kms_key_alias" {
  description = "Alias of the Vault auto-unseal KMS key."
  value       = aws_kms_alias.vault_auto_unseal.name
}
