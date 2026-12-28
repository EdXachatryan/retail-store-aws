# The zone was created by hand first, because its NS records had to be added
# to the parent zone (c-loud.am) for delegation. It is looked up by name and
# imported (instead of created), which keeps those NS records stable.
# prevent_destroy guards against losing them.

data "aws_route53_zone" "existing" {
  name         = var.domain
  private_zone = false
}

import {
  to = aws_route53_zone.main
  id = data.aws_route53_zone.existing.zone_id
}

resource "aws_route53_zone" "main" {
  name    = var.domain
  comment = "Retail store final project, delegated from c-loud.am"

  lifecycle {
    prevent_destroy = true
  }
}
