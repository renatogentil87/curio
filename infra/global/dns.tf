provider "aws" {
  alias  = "r53logs"
  region = "us-east-1"
}

resource "aws_route53_record" "curio" {
  name    = "curio.rrdog.people.aws.dev"
  type    = "A"
  zone_id = "Z0209026UGN9PELUYCU3"
  ttl = 300
  records = ["1.1.1.1"]
}
