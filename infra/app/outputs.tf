output "instance_id" {
  value = aws_instance.app.id
}

output "app_url" {
  description = "Changes if the instance is stopped and started"
  value       = "http://${aws_instance.app.public_ip}:8080"
}

output "monitoring_instance_id" {
  value = one(aws_instance.monitoring[*].id)
}

output "monitoring_private_ip" {
  description = "Where Alloy on the app server sends metrics and logs"
  value       = one(aws_instance.monitoring[*].private_ip)
}

output "log_group" {
  value = aws_cloudwatch_log_group.app.name
}
