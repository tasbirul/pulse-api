variable "region" {
  description = "AWS region for the state bucket and the image repository"
  type        = string
  default     = "ap-southeast-2"
}

variable "github_subject_prefix" {
  description = <<-EOT
    Start of the "sub" claim in GitHub's OIDC token for this repository. It includes
    the numeric owner and repository IDs, so a deleted and re-created repository with
    the same name cannot use the role. Read it with:
    gh api repos/OWNER/REPO/actions/oidc/customization/sub --jq .sub_claim_prefix
  EOT
  type        = string
  default     = "repo:tasbirul@39191900/pulse-api@1518876164"
}
