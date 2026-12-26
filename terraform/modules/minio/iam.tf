# One read/write policy per bucket. Each service user gets only its own.

locals {
  bucket_policies = {
    "${var.assets_bucket}-rw"         = var.assets_bucket
    "${var.backups_bucket}-rw"        = var.backups_bucket
    "${var.media_bucket}-rw"          = var.media_bucket
    "${var.media_previews_bucket}-rw" = var.media_previews_bucket
  }
}

resource "minio_iam_policy" "bucket_rw" {
  for_each = local.bucket_policies

  name = each.key
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:ListBucketMultipartUploads"]
        Resource = ["arn:aws:s3:::${minio_s3_bucket.this[each.value].bucket}"]
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:AbortMultipartUpload",
          "s3:ListMultipartUploadParts",
        ]
        Resource = ["arn:aws:s3:::${minio_s3_bucket.this[each.value].bucket}/*"]
      },
    ]
  })
}

# Upload only: the namespace that writes these backups cannot read or delete
# them, or anyone else's.
resource "minio_iam_policy" "herbal_natural_backup" {
  name = "herbal-natural-backup-write"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
        Resource = ["arn:aws:s3:::${minio_s3_bucket.this[var.backups_bucket].bucket}/herbal-natural/*"]
      },
    ]
  })
}
