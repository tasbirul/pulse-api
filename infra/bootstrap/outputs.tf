output "state_bucket" {
  description = "Put this in backend.hcl for this stack and for infra/app"
  value       = aws_s3_bucket.state.bucket
}

output "ecr_repository_url" {
  description = "Where the release workflow pushes images"
  value       = aws_ecr_repository.app.repository_url
  # Contains the account ID, so keep it out of normal output and logs.
  sensitive = true
}

output "github_actions_role_arn" {
  description = "Store this as the AWS_ROLE_ARN secret in GitHub"
  value       = aws_iam_role.github_actions.arn
  sensitive   = true
}
