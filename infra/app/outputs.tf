output "instance_id" {
  value = aws_instance.app.id
}

output "app_url" {
  description = "Changes if the instance is stopped and started"
  value       = "http://${aws_instance.app.public_ip}:8080"
}

output "log_group" {
  value = aws_cloudwatch_log_group.app.name
}
