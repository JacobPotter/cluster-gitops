# Remote state for every stack in terraform/ (docs/terraform-state.md).
# The bucket name includes the account ID because S3 names are global.
resource "aws_s3_bucket" "state" {
  bucket = "webwizards-tfstate-${var.aws_account_id}"

  lifecycle {
    prevent_destroy = true
  }
}

# Every state write keeps the previous version, so a bad apply or a broken
# migration can be rolled back (docs/terraform-state.md, "Recover").
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# SSE-S3: state is encrypted at rest at no cost. SSE-KMS would add a monthly
# key charge and a key policy to maintain without protecting against anyone
# this single-operator account doesn't already trust with the bucket.
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ACLs off: the account owns every object and only IAM and the bucket policy
# grant access.
resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# State files are a few hundred KB at most, so keeping a year of history plus
# the last 100 versions of each key costs cents. Lock files (*.tflock) are
# written and deleted on every run; the same rule ages out their old versions.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days           = var.noncurrent_version_retention_days
      newer_noncurrent_versions = var.noncurrent_versions_kept
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # A lifecycle rule must not run against an unversioned bucket.
  depends_on = [aws_s3_bucket_versioning.state]
}

data "aws_iam_policy_document" "state" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state.json

  # Put the policy after Block Public Access is in place.
  depends_on = [aws_s3_bucket_public_access_block.state]
}
