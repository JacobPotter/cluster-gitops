output "bucket" {
  description = "State bucket name, as hardcoded in every backend block."
  value       = aws_s3_bucket.state.bucket
}

output "bucket_arn" {
  description = "State bucket ARN."
  value       = aws_s3_bucket.state.arn
}

output "crossplane_iam_user" {
  description = "IAM user for Crossplane's OpenTofu state (create its key with aws iam create-access-key)."
  value       = aws_iam_user.crossplane_opentofu.name
}
