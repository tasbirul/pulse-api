# Canonical publishes the newest Ubuntu image ID in this public parameter.
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/26.04/stable/current/arm64/hvm/ebs-gp3/ami-id"
}

resource "aws_instance" "app" {
  ami                         = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type               = var.instance_type
  subnet_id                   = sort(data.aws_subnets.default.ids)[0]
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.app.name
  associate_public_ip_address = true

  user_data = file("${path.module}/user_data.sh")
  # The script runs only at first boot, so a changed script needs a new server.
  user_data_replace_on_change = true

  # IMDSv2 only. A hop limit of 1 stops containers from reading the role's
  # credentials. Docker itself runs on the host and can still use them.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # Without this, a busy t4g instance bills extra for CPU above its baseline.
  credit_specification {
    cpu_credits = "standard"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 10
    encrypted   = true
  }

  # The deploy workflow finds the server by these tags.
  tags = {
    Name = "pulse-api-${var.environment}"
    Role = "app"
  }

  # A newer Ubuntu image must not replace a running server on the next apply.
  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [aws_iam_role_policy.app]
}
