# A second server for Prometheus, Grafana and Loki, created only when
# enable_monitoring is true. Alloy on the app server sends metrics and logs to it
# over the private network. Grafana has no inbound rule: open it with SSM port
# forwarding.

locals {
  monitoring_count = var.enable_monitoring ? 1 : 0

  # Port numbers the app server sends to.
  monitoring_ports = var.enable_monitoring ? {
    prometheus = 9090
    loki       = 3100
  } : {}
}

resource "aws_security_group" "monitoring" {
  count = local.monitoring_count

  name        = "pulse-api-${var.environment}-monitoring"
  description = "pulse-api ${var.environment}: monitoring server"
  vpc_id      = data.aws_vpc.default.id
}

# Only members of the app server's security group can connect.
resource "aws_vpc_security_group_ingress_rule" "monitoring" {
  for_each = local.monitoring_ports

  security_group_id            = aws_security_group.monitoring[0].id
  description                  = "${each.key} from the app server"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
}

# The app server's outbound rules need the matching permission.
resource "aws_vpc_security_group_egress_rule" "app_to_monitoring" {
  for_each = local.monitoring_ports

  security_group_id            = aws_security_group.app.id
  description                  = "To ${each.key} on the monitoring server"
  referenced_security_group_id = aws_security_group.monitoring[0].id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
}

resource "aws_vpc_security_group_egress_rule" "monitoring_web" {
  for_each = var.enable_monitoring ? toset(["80", "443"]) : toset([])

  security_group_id = aws_security_group.monitoring[0].id
  description       = "Outbound port ${each.value}"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
}

resource "aws_iam_role" "monitoring" {
  count = local.monitoring_count

  name               = "pulse-api-${var.environment}-monitoring"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

resource "aws_iam_role_policy" "monitoring" {
  count = local.monitoring_count

  name   = "monitoring-server"
  role   = aws_iam_role.monitoring[0].id
  policy = data.aws_iam_policy_document.ssm.json
}

resource "aws_iam_instance_profile" "monitoring" {
  count = local.monitoring_count

  name = "pulse-api-${var.environment}-monitoring"
  role = aws_iam_role.monitoring[0].name
}

resource "aws_instance" "monitoring" {
  count = local.monitoring_count

  ami                         = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type               = var.monitoring_instance_type
  subnet_id                   = sort(data.aws_subnets.default.ids)[0]
  vpc_security_group_ids      = [aws_security_group.monitoring[0].id]
  iam_instance_profile        = aws_iam_instance_profile.monitoring[0].name
  associate_public_ip_address = true

  user_data                   = file("${path.module}/user_data_monitoring.sh")
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  credit_specification {
    cpu_credits = "standard"
  }

  # Larger than the app server: it keeps the metrics and logs.
  root_block_device {
    volume_type = "gp3"
    volume_size = 20
    encrypted   = true
  }

  tags = {
    Name = "pulse-api-${var.environment}-monitoring"
    Role = "monitoring"
  }

  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [aws_iam_role_policy.monitoring]
}
