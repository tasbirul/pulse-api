# The account's default VPC is enough for one public server.
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }

  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

# There is no rule for port 22. Commands reach the server through SSM instead.
resource "aws_security_group" "app" {
  name        = "pulse-api-${var.environment}"
  description = "pulse-api ${var.environment}: app port in, web out"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "app" {
  security_group_id = aws_security_group.app.id
  description       = "The app"
  cidr_ipv4         = var.app_ingress_cidr
  ip_protocol       = "tcp"
  from_port         = 8080
  to_port           = 8080
}

# Outbound: HTTPS for SSM, ECR and CloudWatch, HTTP for Ubuntu package mirrors.
resource "aws_vpc_security_group_egress_rule" "web" {
  for_each = toset(["80", "443"])

  security_group_id = aws_security_group.app.id
  description       = "Outbound port ${each.value}"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
}
