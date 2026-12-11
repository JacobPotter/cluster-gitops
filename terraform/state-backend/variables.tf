variable "aws_region" {
  description = "Region of the state bucket. The backend blocks hardcode the same value."
  type        = string
  default     = "us-east-2"
}

variable "aws_account_id" {
  description = "Paid AWS account that owns the state bucket (the dns-paid profile)."
  type        = string
  default     = "124393376418"
}

variable "noncurrent_version_retention_days" {
  description = "Days a superseded state version is kept before S3 may expire it. The newest noncurrent_versions_kept versions of each key are kept regardless."
  type        = number
  default     = 365
}

variable "noncurrent_versions_kept" {
  description = "Number of most recent noncurrent versions of each key that never expire."
  type        = number
  default     = 100
}
