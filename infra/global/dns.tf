provider "aws" {
  alias  = "r53logs"
  region = "us-east-1"
}

import {
  to = aws_route53_zone.parent
  id = "Z0209026UGN9PELUYCU3"
}

resource "aws_route53_zone" "parent" {
  name    = "rrdog.people.aws.dev"
  comment = ""

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "dev-curio" {
  name    = "dev.curio.rrdog.people.aws.dev"
  type    = "A"
  zone_id = aws_route53_zone.parent.id
  ttl = 300
  records = ["1.1.1.1"]
}
