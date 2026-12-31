resource "aws_cloudwatch_log_group" "app" {
  name              = "/pulse-api/${var.environment}"
  retention_in_days = var.log_retention_days
}
