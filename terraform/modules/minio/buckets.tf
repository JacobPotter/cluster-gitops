# Application and backup buckets, with lifecycle rules. MinIO cleans up stale
# multipart uploads itself (api stale_uploads_expiry, 24h by default), and does
# not keep AbortIncompleteMultipartUpload rules, so none are declared here.

resource "minio_s3_bucket" "this" {
  for_each = toset([var.assets_bucket, var.backups_bucket, var.media_bucket, var.media_previews_bucket])

  bucket = each.key
  acl    = "private"
}

# Backups keep earlier versions so an overwritten or deleted snapshot can be
# recovered until noncurrent versions expire.
resource "minio_s3_bucket_versioning" "backups" {
  bucket = minio_s3_bucket.this[var.backups_bucket].bucket

  versioning_configuration {
    status = "Enabled"
  }
}

resource "minio_ilm_policy" "assets" {
  bucket = minio_s3_bucket.this[var.assets_bucket].bucket

  # Assets uploaded by poke-db-pr-* preview environments live under previews/.
  rule {
    id         = "expire-preview-assets"
    filter     = "previews/"
    expiration = "${var.preview_asset_retention_days}d"
  }
}

resource "minio_ilm_policy" "backups" {
  bucket = minio_s3_bucket.this[var.backups_bucket].bucket

  rule {
    id         = "expire-backups"
    expiration = "${var.backup_retention_days}d"
  }

  rule {
    id = "expire-noncurrent-versions"
    noncurrent_expiration {
      days = "${var.noncurrent_version_retention_days}d"
    }
  }

  depends_on = [minio_s3_bucket_versioning.backups]
}

# Product images are public content: anyone who can reach the route may fetch an
# object, but not list the bucket.
resource "minio_s3_bucket_policy" "media_public_read" {
  bucket = minio_s3_bucket.this[var.media_bucket].bucket
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = ["*"] }
        Action    = ["s3:GetObject"]
        Resource  = ["arn:aws:s3:::${minio_s3_bucket.this[var.media_bucket].bucket}/*"]
      },
    ]
  })
}

# The same for preview uploads, in their own bucket so that a preview cannot
# touch production images. No lifecycle rule: a long-lived preview would lose its
# images. Each preview deletes its own pr-<N>/ when it closes.
resource "minio_s3_bucket_policy" "media_previews_public_read" {
  bucket = minio_s3_bucket.this[var.media_previews_bucket].bucket
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = ["*"] }
        Action    = ["s3:GetObject"]
        Resource  = ["arn:aws:s3:::${minio_s3_bucket.this[var.media_previews_bucket].bucket}/*"]
      },
    ]
  })
}
