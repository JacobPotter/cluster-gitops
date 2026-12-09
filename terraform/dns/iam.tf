# Access keys are created out of band (aws iam create-access-key) and seeded
# into Vault, so no secret ever lands in this stack's state.

locals {
  zone_arns = values(local.managed_zones)
  apexes    = keys(local.managed_zones)
}

# cert-manager DNS-01: only TXT records named _acme-challenge.* in the managed
# zones (a wildcard *.x is validated at _acme-challenge.x).
resource "aws_iam_user" "cert_manager_dns" {
  name = "cert-manager-dns"

  tags = {
    ManagedBy = "Terraform"
  }
}

data "aws_iam_policy_document" "cert_manager_dns" {
  statement {
    sid       = "GetChange"
    effect    = "Allow"
    actions   = ["route53:GetChange"]
    resources = ["arn:aws:route53:::change/*"]
  }

  statement {
    sid       = "FindZones"
    effect    = "Allow"
    actions   = ["route53:ListHostedZonesByName"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadRecords"
    effect    = "Allow"
    actions   = ["route53:ListResourceRecordSets"]
    resources = local.zone_arns
  }

  statement {
    sid       = "ChangeAcmeChallengeTxt"
    effect    = "Allow"
    actions   = ["route53:ChangeResourceRecordSets"]
    resources = local.zone_arns

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "route53:ChangeResourceRecordSetsRecordTypes"
      values   = ["TXT"]
    }

    condition {
      test     = "ForAllValues:StringLike"
      variable = "route53:ChangeResourceRecordSetsNormalizedRecordNames"
      values   = ["_acme-challenge.*"]
    }

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "route53:ChangeResourceRecordSetsActions"
      values   = ["CREATE", "UPSERT", "DELETE"]
    }

    # ForAllValues passes when a key is absent; require both keys to be present.
    condition {
      test     = "Null"
      variable = "route53:ChangeResourceRecordSetsRecordTypes"
      values   = ["false"]
    }

    condition {
      test     = "Null"
      variable = "route53:ChangeResourceRecordSetsNormalizedRecordNames"
      values   = ["false"]
    }
  }
}

resource "aws_iam_user_policy" "cert_manager_dns" {
  name   = "route53-acme-challenge"
  user   = aws_iam_user.cert_manager_dns.name
  policy = data.aws_iam_policy_document.cert_manager_dns.json
}

# DDNS CronJob: only UPSERT of the apex A record of each managed zone.
resource "aws_iam_user" "ddns_updater" {
  name = "ddns-updater"

  tags = {
    ManagedBy = "Terraform"
  }
}

data "aws_iam_policy_document" "ddns_updater" {
  statement {
    sid       = "GetChange"
    effect    = "Allow"
    actions   = ["route53:GetChange"]
    resources = ["arn:aws:route53:::change/*"]
  }

  statement {
    sid       = "FindZones"
    effect    = "Allow"
    actions   = ["route53:ListHostedZonesByName"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadRecords"
    effect    = "Allow"
    actions   = ["route53:ListResourceRecordSets"]
    resources = local.zone_arns
  }

  statement {
    sid       = "UpsertApexA"
    effect    = "Allow"
    actions   = ["route53:ChangeResourceRecordSets"]
    resources = local.zone_arns

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "route53:ChangeResourceRecordSetsRecordTypes"
      values   = ["A"]
    }

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "route53:ChangeResourceRecordSetsNormalizedRecordNames"
      values   = local.apexes
    }

    condition {
      test     = "ForAllValues:StringEquals"
      variable = "route53:ChangeResourceRecordSetsActions"
      values   = ["UPSERT"]
    }

    condition {
      test     = "Null"
      variable = "route53:ChangeResourceRecordSetsRecordTypes"
      values   = ["false"]
    }

    condition {
      test     = "Null"
      variable = "route53:ChangeResourceRecordSetsNormalizedRecordNames"
      values   = ["false"]
    }
  }
}

resource "aws_iam_user_policy" "ddns_updater" {
  name   = "route53-ddns-apex"
  user   = aws_iam_user.ddns_updater.name
  policy = data.aws_iam_policy_document.ddns_updater.json
}
