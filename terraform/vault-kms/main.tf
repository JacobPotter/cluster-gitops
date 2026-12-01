resource "aws_kms_key" "vault_auto_unseal" {
  description             = "KMS key for HashiCorp Vault auto-unseal"
  deletion_window_in_days = 30
  enable_key_rotation     = false

  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name      = "vault-auto-unseal"
    ManagedBy = "Terraform"
  }
}

resource "aws_kms_alias" "vault_auto_unseal" {
  name          = var.kms_key_alias
  target_key_id = aws_kms_key.vault_auto_unseal.key_id
}

data "aws_iam_policy_document" "vault_kms_access" {
  statement {
    sid    = "UseVaultAutoUnsealKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey",
    ]

    resources = [aws_kms_key.vault_auto_unseal.arn]
  }
}

resource "aws_iam_user_policy" "vault_kms_access" {
  name   = "vault-kms-access"
  user   = var.vault_iam_user_name
  policy = data.aws_iam_policy_document.vault_kms_access.json
}
