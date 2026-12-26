# State of the OpenTofu workspaces that Crossplane runs in the cluster
# (docs/crossplane.md). Its access key is created out of band (aws iam
# create-access-key) and stored in Vault, so no secret lands in this state.
resource "aws_iam_user" "crossplane_opentofu" {
  name = "crossplane-opentofu"
}

data "aws_iam_policy_document" "crossplane_opentofu" {
  # Unconditional, because S3 answers 403 instead of 404 for a missing key
  # otherwise. It exposes the other stacks' key names, not their contents.
  statement {
    sid       = "ListStateKeys"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  # No s3:DeleteObjectVersion: a deleted state can be recovered.
  statement {
    sid     = "OwnState"
    effect  = "Allow"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "${aws_s3_bucket.state.arn}/crossplane.tfstate*",
      "${aws_s3_bucket.state.arn}/crossplane/*",
    ]
  }
}

resource "aws_iam_user_policy" "crossplane_opentofu" {
  name   = "opentofu-state"
  user   = aws_iam_user.crossplane_opentofu.name
  policy = data.aws_iam_policy_document.crossplane_opentofu.json
}
