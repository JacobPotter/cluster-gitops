output "bucket" {
  description = "State bucket name, as hardcoded in every backend block."
  value       = aws_s3_bucket.state.bucket
}

output "bucket_arn" {
  description = "State bucket ARN."
  value       = aws_s3_bucket.state.arn
}
