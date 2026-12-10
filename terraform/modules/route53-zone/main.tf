resource "aws_route53_zone" "this" {
  name    = var.zone_name
  comment = var.comment

  lifecycle {
    prevent_destroy = true
  }

  tags = {
    ManagedBy = "Terraform"
  }
}

# The DDNS CronJob in platform/dns UPSERTs the value whenever the home IP
# changes; Terraform only creates the record set.
resource "aws_route53_record" "apex" {
  zone_id = aws_route53_zone.this.zone_id
  name    = var.zone_name
  type    = "A"
  ttl     = var.apex_ttl
  records = [var.apex_ip]

  lifecycle {
    ignore_changes = [records]
  }
}

resource "aws_route53_record" "this" {
  for_each = var.records

  zone_id = aws_route53_zone.this.zone_id
  name    = each.value.name == "" ? var.zone_name : "${each.value.name}.${var.zone_name}"
  type    = upper(each.value.type)
  ttl     = each.value.ttl
  records = each.value.records
}
