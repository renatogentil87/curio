provider "aws" {
  alias  = "r53"
  region = "us-east-1"
  # Spring Clean (installed in the central account) deletes untagged resources.
  # This tag exempts everything this provider creates.
  default_tags {
    tags = {
      "auto-delete" = "never"
    }
  }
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

data "aws_lb" "this" {
  provider = aws.dev
  name     = "dev-curio-web"
}

resource "aws_route53_record" "dev-curio" {
  zone_id = aws_route53_zone.parent.id
  name    = "dev.curio.rrdog.people.aws.dev"
  type    = "A"

  alias {
    name                   = data.aws_lb.this.dns_name
    zone_id                = data.aws_lb.this.zone_id
    evaluate_target_health = true
  }
}

data "aws_lb" "this_stage" {
  provider = aws.stage
  name     = "stage-curio-web"
}
resource "aws_route53_record" "stage-curio" {
  zone_id = aws_route53_zone.parent.id
  name    = "stage.curio.rrdog.people.aws.dev"
  type    = "A"
  alias {
    name                   = data.aws_lb.this_stage.dns_name
    zone_id                = data.aws_lb.this_stage.zone_id
    evaluate_target_health = true
  }
}



