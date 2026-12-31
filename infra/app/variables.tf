variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-southeast-2"
}

# No default: you must say which environment you are changing.
variable "environment" {
  description = "staging or production"
  type        = string

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "instance_type" {
  description = "Arm (Graviton) instance type"
  type        = string
  default     = "t4g.micro"
}

variable "log_retention_days" {
  description = "How long CloudWatch keeps the app's logs"
  type        = number
  default     = 14
}

variable "app_ingress_cidr" {
  description = "Who may reach the app on port 8080"
  type        = string
  default     = "0.0.0.0/0"
}

variable "enable_monitoring" {
  description = "Create a second server for Prometheus, Grafana and Loki"
  type        = bool
  default     = false
}

variable "monitoring_instance_type" {
  description = "Arm (Graviton) instance type of the monitoring server"
  type        = string
  default     = "t4g.small"
}
